# frozen_string_literal: true

require "digest"
require "fileutils"
require "json"
require "open3"
require "tmpdir"
require_relative "downloader"
require_relative "errors"
require_relative "json_file"
require_relative "maven"
require_relative "zip_reader"

module MinePractice
  # Installs NeoForge and Forge from their installer jars into a standard
  # version JSON file plus processed libraries inside +layout.libraries+.
  #
  # Supports both formats:
  # - Modern (NeoForge & Forge 1.13+): install_profile.json with "processors"
  #   and an embedded version.json.
  # - Legacy (Forge <= 1.12.2): install_profile.json with "versionInfo" and
  #   "install.filePath" (the universal jar inside the installer zip).
  class ForgeInstaller
    def initialize(downloader:, platform:, processor_runner: nil)
      @downloader = downloader
      @platform = platform
      @processor_runner = processor_runner || method(:run_processor)
    end

    # Runs the installer jar and writes the version profile JSON at
    # +layout.version_json(id)+. Returns the parsed profile Hash.
    def install(installer_jar:, vanilla_jar:, java_path:, id:, layout:, progress: ->(**) {})
      profile_path = layout.version_json(id)
      saved = JsonFile.read(profile_path)
      return saved if saved.is_a?(Hash) && saved["id"] == id

      zip = ZipReader.new(installer_jar)
      install_profile = read_json(zip, "install_profile.json")
      unless install_profile.is_a?(Hash)
        raise BadResponseError, "Installer jar has no valid install_profile.json"
      end

      profile = if install_profile.key?("versionInfo")
                  install_legacy(zip, install_profile, id: id, layout: layout)
                else
                  install_modern(zip, install_profile, installer_jar: installer_jar, vanilla_jar: vanilla_jar,
                                                       java_path: java_path, id: id, layout: layout, progress: progress)
                end

      JsonFile.write(profile_path, profile)
      profile
    end

    # Extracts the Main-Class attribute from a JAR's META-INF/MANIFEST.MF.
    def self.jar_main_class(jar_path)
      manifest = nil
      ZipReader.new(jar_path).each_file do |entry, data|
        if entry.name.casecmp("META-INF/MANIFEST.MF").zero?
          manifest = data.force_encoding(Encoding::UTF_8)
          break
        end
      end
      raise BadResponseError, "#{File.basename(jar_path)} has no META-INF/MANIFEST.MF" unless manifest

      # Unfold RFC 822 / JAR manifest continuation lines (lines starting with a single space).
      unfolded = manifest.gsub(/\r?\n /, "")
      match = unfolded.match(/^Main-Class:\s*(.+?)\s*$/i)
      raise BadResponseError, "#{File.basename(jar_path)} manifest has no Main-Class" unless match

      match[1]
    end

    private

    def install_legacy(zip, install_profile, id:, layout:)
      install_info = install_profile["install"]
      version_info = install_profile["versionInfo"]
      unless install_info.is_a?(Hash) && version_info.is_a?(Hash)
        raise BadResponseError, "Legacy install_profile.json is missing install or versionInfo"
      end

      file_path = install_info["filePath"]
      maven_name = install_info["path"]
      if file_path.is_a?(String) && maven_name.is_a?(String)
        dest = File.join(layout.libraries, Maven.path(maven_name))
        extract_single(zip, file_path.sub(%r{\A/+}, ""), dest)
      end

      version_info.merge("id" => id)
    end

    def install_modern(zip, install_profile, installer_jar:, vanilla_jar:, java_path:, id:, layout:, progress:)
      json_entry = (install_profile["json"] || "version.json").sub(%r{\A/+}, "")
      version_json = read_json(zip, json_entry)
      unless version_json.is_a?(Hash)
        raise BadResponseError, "Installer jar has no valid #{json_entry}"
      end

      extract_maven_dir(zip, layout.libraries)
      download_libraries(Array(install_profile["libraries"]), layout, progress)

      Dir.mktmpdir("minepractice-forge-") do |tmp|
        data = resolve_data_map(zip, install_profile["data"], layout, tmp,
                                vanilla_jar: vanilla_jar, installer_jar: installer_jar,
                                minecraft: install_profile["minecraft"])
        processors = Array(install_profile["processors"]).select do |p|
          sides = p["sides"]
          sides.nil? || Array(sides).include?("client")
        end

        processors.each do |processor|
          next if outputs_valid?(processor["outputs"], data, layout.libraries)

          jar_coord = processor.fetch("jar")
          jar_path = File.join(layout.libraries, Maven.path(jar_coord))
          raise Error, "Missing processor library #{jar_coord}" unless File.file?(jar_path)

          cp_entries = [jar_coord, *Array(processor["classpath"])].uniq
          classpath = cp_entries.map { |coord| File.join(layout.libraries, Maven.path(coord)) }
          main_class = self.class.jar_main_class(jar_path)
          args = Array(processor["args"]).map { |arg| substitute(arg.to_s, data, layout.libraries) }

          @processor_runner.call(java_path, classpath, main_class, args)
          verify_outputs!(processor["outputs"], data, layout.libraries, main_class)
        end
      end

      version_json.merge("id" => id)
    end

    def read_json(zip, entry_name)
      raw = nil
      zip.each_file do |entry, data|
        if entry.name == entry_name
          raw = data.force_encoding(Encoding::UTF_8)
          break
        end
      end
      return nil unless raw

      JSON.parse(raw)
    rescue JSON::ParserError => e
      raise BadResponseError, "Invalid JSON in #{entry_name}: #{e.message}"
    end

    def extract_single(zip, entry_name, dest)
      found = false
      zip.each_file do |entry, data|
        if entry.name == entry_name
          FileUtils.mkdir_p(File.dirname(dest))
          File.binwrite(dest, data)
          found = true
          break
        end
      end
      raise BadResponseError, "Installer jar is missing #{entry_name}" unless found
    end

    def extract_maven_dir(zip, libraries_dir)
      root = File.expand_path(libraries_dir)
      zip.each_file do |entry, data|
        next unless entry.name.start_with?("maven/")

        rel = entry.name.delete_prefix("maven/")
        next if rel.empty? || rel.end_with?("/")

        target = File.expand_path(rel, root)
        unless target.start_with?(root + File::SEPARATOR)
          raise ZipError, "Installer entry #{entry.name.inspect} escapes libraries folder"
        end

        FileUtils.mkdir_p(File.dirname(target))
        File.binwrite(target, data)
      end
    end

    def download_libraries(libraries, layout, progress)
      downloads = []
      libraries.each do |lib|
        artifact = lib.dig("downloads", "artifact")
        next unless artifact.is_a?(Hash)

        url = artifact["url"].to_s
        next if url.empty?

        rel = artifact["path"] || Maven.path(lib.fetch("name"))
        dest = File.join(layout.libraries, rel)
        downloads << Download.new(url: url, path: dest, sha1: artifact["sha1"], size: artifact["size"])
      end
      return if downloads.empty?

      @downloader.fetch_all(downloads, progress: lambda { |p|
        progress.call(stage: "downloading", files_done: p.files_done, files_total: p.files_total,
                      bytes_done: p.bytes_done, bytes_total: p.bytes_total)
      })
    end

    def resolve_data_map(zip, raw_data, layout, tmp, vanilla_jar:, installer_jar:, minecraft:)
      map = {
        "SIDE" => "client",
        "MINECRAFT_JAR" => vanilla_jar,
        "MINECRAFT_VERSION" => minecraft.to_s,
        "ROOT" => layout.root,
        "INSTALLER" => installer_jar,
        "LIBRARY_DIR" => layout.libraries,
      }
      return map unless raw_data.is_a?(Hash)

      raw_data.each do |key, sides|
        raw_val = sides.is_a?(Hash) ? sides["client"] : sides
        next unless raw_val.is_a?(String)

        map[key] = resolve_data_value(zip, raw_val, layout.libraries, tmp)
      end
      map
    end

    def resolve_data_value(zip, value, libraries_dir, tmp)
      if value.start_with?("'") && value.end_with?("'")
        value[1..-2]
      elsif value.start_with?("[") && value.end_with?("]")
        File.join(libraries_dir, Maven.path(value[1..-2]))
      elsif value.start_with?("/")
        rel = value.sub(%r{\A/+}, "")
        dest = File.expand_path(rel, tmp)
        unless dest.start_with?(File.expand_path(tmp) + File::SEPARATOR)
          raise ZipError, "Installer data entry #{value.inspect} escapes temp folder"
        end

        extract_single(zip, rel, dest)
        dest
      else
        value
      end
    end

    def substitute(value, data, libraries_dir)
      if value.start_with?("[") && value.end_with?("]")
        return File.join(libraries_dir, Maven.path(value[1..-2]))
      end
      if value.start_with?("'") && value.end_with?("'")
        return value[1..-2]
      end

      value.gsub(/\{([A-Z0-9_]+)\}/) { data.fetch(Regexp.last_match(1), Regexp.last_match(0)) }
    end

    def outputs_valid?(outputs, data, libraries_dir)
      return false unless outputs.is_a?(Hash) && !outputs.empty?

      outputs.all? do |raw_path, raw_hash|
        path = substitute(raw_path.to_s, data, libraries_dir)
        expected = raw_hash.to_s.delete_prefix("'").delete_suffix("'").downcase
        File.file?(path) && expected.match?(/\A\h{40}\z/) && Digest::SHA1.file(path).hexdigest == expected
      end
    end

    def verify_outputs!(outputs, data, libraries_dir, label)
      return unless outputs.is_a?(Hash)

      outputs.each do |raw_path, raw_hash|
        path = substitute(raw_path.to_s, data, libraries_dir)
        expected = raw_hash.to_s.delete_prefix("'").delete_suffix("'").downcase
        raise Error, "Processor #{label} did not create #{path}" unless File.file?(path)
        next unless expected.match?(/\A\h{40}\z/)

        actual = Digest::SHA1.file(path).hexdigest
        if actual != expected
          raise Error, "Processor #{label} output checksum mismatch for #{File.basename(path)}"
        end
      end
    end

    def run_processor(java_path, classpath, main_class, args)
      cp = classpath.join(@platform.classpath_separator)
      output, status = Open3.capture2e(java_path, "-cp", cp, main_class, *args)
      return if status.success?

      detail = output.force_encoding(Encoding::UTF_8).encode(Encoding::UTF_8, invalid: :replace, undef: :replace).strip
      detail = detail.lines.last(8).join.strip
      raise Error, "Loader processor #{main_class} failed (exit #{status.exitstatus})#{detail.empty? ? '' : ": #{detail}"}"
    end
  end
end
