# frozen_string_literal: true

require "fileutils"
require "zlib"
require_relative "errors"

module MinePractice
  class ZipError < Error
    def code = "bad_archive"
  end

  # Just enough of the ZIP format to unpack native-library jars: the central
  # directory, "stored" and "deflated" entries, and CRC checks. No ZIP64, no
  # encryption. Ruby's standard library has no ZIP reader; Zlib does the inflating.
  class ZipReader
    END_OF_CENTRAL_DIRECTORY = 0x06054b50
    CENTRAL_FILE_HEADER = 0x02014b50
    LOCAL_FILE_HEADER = 0x04034b50
    STORED = 0
    DEFLATED = 8

    Entry = Data.define(:name, :method, :crc32, :compressed_size, :size, :local_header_offset) do
      def directory? = name.end_with?("/")
    end

    def initialize(path)
      @path = path
    end

    def entries
      @entries ||= File.open(@path, "rb") { |f| read_central_directory(f) }
    end

    # Calls the block with each file entry and its contents.
    def each_file
      File.open(@path, "rb") do |f|
        entries.reject(&:directory?).each { |entry| yield entry, read_entry(f, entry) }
      end
    end

    # Unpacks every file into +dest+, skipping names that start with any of
    # +exclude+ (e.g. "META-INF/"). Refuses names that would land outside +dest+.
    def extract(dest, exclude: [])
      root = File.expand_path(dest)
      each_file do |entry, data|
        next if exclude.any? { |prefix| entry.name.start_with?(prefix) }

        target = File.expand_path(entry.name, root)
        raise ZipError, "#{@path}: entry #{entry.name.inspect} escapes the target folder" unless target.start_with?(root + File::SEPARATOR)

        FileUtils.mkdir_p(File.dirname(target))
        File.binwrite(target, data)
      end
    end

    # The contents of the entry called +name+, or nil if there is none. Refused
    # if it is larger than +max_bytes+.
    def read(name, max_bytes:)
      entry = entries.find { |e| e.name == name } or return nil
      raise ZipError, "#{@path}: #{name} is too large" if entry.size > max_bytes

      data = +"".b
      inflate(entry) { |chunk| data << chunk }
      data.force_encoding(Encoding::UTF_8)
    end

    # Writes one entry to +target+, replacing it, without holding it in memory.
    def extract_entry(entry, target)
      FileUtils.mkdir_p(File.dirname(target))
      File.open(target, "wb") { |out| inflate(entry) { |chunk| out.write(chunk) } }
    end

    private

    CHUNK = 256 * 1024
    private_constant :CHUNK

    # Yields the contents of +entry+ in chunks. Stops as soon as there is more
    # than its declared size, so a small file can't unpack into a huge one.
    def inflate(entry)
      File.open(@path, "rb") do |file|
        seek_to_data(file, entry)
        size = 0
        crc = 0
        output = lambda do |chunk|
          size += chunk.bytesize
          raise ZipError, "#{@path}: #{entry.name} is larger than it says" if size > entry.size

          crc = Zlib.crc32(chunk, crc)
          yield chunk
        end
        unpack(file, entry, output)
        unless size == entry.size && crc == entry.crc32
          raise ZipError, "#{@path}: #{entry.name} is corrupt (CRC mismatch)"
        end
      end
    rescue Zlib::Error => e
      raise ZipError, "#{@path}: #{entry.name} is corrupt (#{e.message})"
    end

    def unpack(file, entry, output)
      unless [STORED, DEFLATED].include?(entry.method)
        raise ZipError, "#{@path}: #{entry.name} uses unsupported compression #{entry.method}"
      end

      inflater = Zlib::Inflate.new(-Zlib::MAX_WBITS) if entry.method == DEFLATED
      left = entry.compressed_size
      while left.positive?
        raw = file.read([CHUNK, left].min) or raise ZipError, "#{@path}: #{entry.name} is cut off"
        left -= raw.bytesize
        # With a block, zlib hands out its output in small pieces.
        inflater ? inflater.inflate(raw) { |chunk| output.call(chunk) } : output.call(raw)
      end
    ensure
      inflater&.close
    end

    def seek_to_data(file, entry)
      file.seek(entry.local_header_offset)
      signature, name_len, extra_len = file.read(30)&.unpack("V x22 v v")
      raise ZipError, "#{@path}: damaged entry #{entry.name}" unless signature == LOCAL_FILE_HEADER && extra_len

      file.seek(name_len + extra_len, IO::SEEK_CUR)
    end

    def read_central_directory(file)
      size = file.size
      tail_size = [size, 65_557].min
      file.seek(size - tail_size)
      tail = file.read(tail_size)
      eocd = tail.rindex([END_OF_CENTRAL_DIRECTORY].pack("V"))
      raise ZipError, "#{@path} is not a ZIP file" unless eocd

      count, _dir_size, dir_offset = tail.byteslice(eocd + 10, 10).unpack("vVV")
      raise ZipError, "#{@path} uses ZIP64, which is not supported" if dir_offset == 0xffffffff

      file.seek(dir_offset)
      Array.new(count) { read_central_entry(file) }
    end

    def read_central_entry(file)
      header = file.read(46)
      raise ZipError, "#{@path}: damaged central directory" unless header&.bytesize == 46

      signature, method, crc, compressed, size, name_len, extra_len, comment_len, offset =
        header.unpack("V x6 v x4 V V V v v v x8 V")
      raise ZipError, "#{@path}: damaged central directory" unless signature == CENTRAL_FILE_HEADER

      name = file.read(name_len).to_s.force_encoding(Encoding::UTF_8)
      file.seek(extra_len + comment_len, IO::SEEK_CUR)
      Entry.new(name: name, method: method, crc32: crc, compressed_size: compressed, size: size,
                local_header_offset: offset)
    end

    def read_entry(file, entry)
      file.seek(entry.local_header_offset)
      signature, name_len, extra_len = file.read(30).unpack("V x22 v v")
      raise ZipError, "#{@path}: damaged entry #{entry.name}" unless signature == LOCAL_FILE_HEADER

      file.seek(name_len + extra_len, IO::SEEK_CUR)
      raw = file.read(entry.compressed_size)
      data = case entry.method
             when STORED then raw
             when DEFLATED then Zlib::Inflate.new(-Zlib::MAX_WBITS).then { |z| z.inflate(raw).tap { z.close } }
             else raise ZipError, "#{@path}: #{entry.name} uses unsupported compression #{entry.method}"
             end
      raise ZipError, "#{@path}: #{entry.name} is corrupt (CRC mismatch)" unless Zlib.crc32(data) == entry.crc32

      data
    end
  end
end
