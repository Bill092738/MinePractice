# frozen_string_literal: true

require_relative "test_helper"
require_relative "cli_ux_test"

# Writes small ZIP files. +lie+: name => the size to claim for that entry.
module PackZip
  module_function

  def write(path, files, lie: {})
    body = "".b
    central = "".b
    files.each do |name, data|
      data = data.b
      packed = Zlib::Deflate.new(9, -Zlib::MAX_WBITS).then { |z| z.deflate(data, Zlib::FINISH).tap { z.close } }
      size = lie.fetch(name, data.bytesize)
      common = [20, 0x800, 8, 0, 0, Zlib.crc32(data), packed.bytesize, size, name.bytesize, 0].pack("v5V3v2")
      central << [0x02014b50, 20].pack("Vv") << common << [0, 0, 0, 0, body.bytesize].pack("v3VV") << name.b
      body << [0x04034b50].pack("V") << common << name.b << packed
    end
    tail = [0x06054b50, 0, 0, files.size, files.size, central.bytesize, body.bytesize, 0].pack("Vv4V2v")
    File.binwrite(path, body + central + tail)
    path
  end
end

module ContentFixtures
  API = MinePractice::Modrinth::API
  JAR = "a mod"

  def hashes(body) = { "sha1" => Digest::SHA1.hexdigest(body), "sha512" => Digest::SHA512.hexdigest(body) }

  def pack_file(path, body = JAR, **extra)
    { "path" => path, "hashes" => hashes(body), "fileSize" => body.bytesize,
      "downloads" => ["https://cdn.modrinth.com/data/AAA/versions/v1/#{File.basename(path)}"] }.merge(extra.transform_keys(&:to_s))
  end

  def index(**changes)
    { "formatVersion" => 1, "game" => "minecraft", "versionId" => "1.0", "name" => "Test pack",
      "files" => [pack_file("mods/a.jar")], "dependencies" => { "minecraft" => "1.21.4", "fabric-loader" => "0.16.9" } }
      .merge(changes.transform_keys(&:to_s))
  end

  def pack(files = {}, lie: {}, **changes)
    path = File.join(temp_data_dir, "test.mrpack")
    PackZip.write(path, { "modrinth.index.json" => JSON.generate(index(**changes)) }.merge(files), lie: lie)
  end
end

class ModpackTest < Minitest::Test
  include ContentFixtures

  def read(...) = MinePractice::Modpack.new(pack(...), windows: false)

  def refuse(pattern, ...)
    error = assert_raises(MinePractice::ModpackError) { read(...) }
    assert_match pattern, error.message
  end

  def test_reads_a_pack_for_each_loader_and_for_vanilla
    { "fabric-loader" => "fabric", "quilt-loader" => "quilt", "forge" => "forge", "neoforge" => "neoforge" }.each do |id, type|
      found = read(dependencies: { "minecraft" => "1.20.1", id => "47.4.10" })
      assert_equal({ "type" => type, "version" => "47.4.10" }, found.loader)
    end
    vanilla = read(dependencies: { "minecraft" => "1.20.1" })
    assert_nil vanilla.loader
    assert_equal ["1.20.1", "Test pack", "1.0"], [vanilla.minecraft, vanilla.name, vanilla.number]
    assert_equal %w[AAA v1], vanilla.files.first.modrinth_ids
  end

  def test_skips_server_files_and_tells_optional_ones_apart
    found = read(files: [pack_file("mods/a.jar"), pack_file("mods/s.jar", env: { client: "unsupported", server: "required" }.transform_keys(&:to_s)),
                         pack_file("mods/o.jar", env: { "client" => "optional", "server" => "optional" })])
    assert_equal ["mods/a.jar"], found.required.map(&:path)
    assert_equal ["mods/o.jar"], found.optional.map(&:path)
  end

  def test_refuses_paths_that_leave_the_game_folder
    ["", "/etc/passwd", "../x", "mods/../../x", "mods/./x", "C:/x", "mods\\x", "mods//x", "mods/", "a\u0000b", nil, 5].each do |path|
      refuse(/unsafe path/, files: [pack_file("mods/a.jar").merge("path" => path)])
    end
    refuse(/unsafe path/, { "overrides/../../x" => "bad" })
    refuse(/unsafe path/, { "client-overrides//x" => "bad" })
  end

  def test_refuses_names_windows_reserves_only_there
    %w[config/con.txt mods/a.jar. config/a?b].each do |path|
      file = pack(files: [pack_file("mods/a.jar").merge("path" => path)])
      MinePractice::Modpack.new(file, windows: false)
      assert_raises(MinePractice::ModpackError) { MinePractice::Modpack.new(file, windows: true) }
    end
  end

  def test_refuses_the_same_path_twice_in_any_case
    refuse(/twice/, files: [pack_file("mods/a.jar"), pack_file("mods/A.jar")])
  end

  def test_refuses_other_hosts_and_plain_http
    ["http://cdn.modrinth.com/a", "https://evil.example/a", "https://cdn.modrinth.com.evil.example/a", "https://x@cdn.modrinth.com/a",
     "file:///etc/passwd", "not a url", 3].each do |url|
      refuse(/a site modpacks may use/, files: [pack_file("mods/a.jar", downloads: [url])])
    end
  end

  def test_refuses_files_without_both_checksums
    refuse(/checksums/, files: [pack_file("mods/a.jar", hashes: { "sha1" => "a" * 40 })])
    refuse(/checksums/, files: [pack_file("mods/a.jar", hashes: { "sha1" => "nope", "sha512" => "b" * 128 })])
  end

  def test_refuses_what_it_cannot_install
    refuse(/newer/, formatVersion: 2)
    refuse(/not Minecraft/, game: "terraria")
    refuse(/which Minecraft/, dependencies: {})
    refuse(/liteloader/, dependencies: { "minecraft" => "1.12.2", "liteloader" => "1" })
    refuse(/more than one/, dependencies: { "minecraft" => "1.21", "forge" => "1", "neoforge" => "1" })
    refuse(/version can't be used/, dependencies: { "minecraft" => "../../x" })
    refuse(/version can't be used/, dependencies: { "minecraft" => "1.21", "forge" => "a/b" })
    refuse(/list of files/, files: "none")
  end

  def test_refuses_what_is_not_a_pack
    path = File.join(temp_data_dir, "x.mrpack")
    PackZip.write(path, { "readme.txt" => "hello" })
    assert_match(/has no modrinth/, assert_raises(MinePractice::ModpackError) { MinePractice::Modpack.new(path) }.message)
    PackZip.write(path, { "modrinth.index.json" => "{" })
    assert_raises(MinePractice::ModpackError) { MinePractice::Modpack.new(path) }
    File.write(path, "hello")
    assert_raises(MinePractice::ZipError) { MinePractice::Modpack.new(path) }
  end

  def test_client_overrides_go_over_overrides_and_server_ones_are_ignored
    found = read({ "overrides/config/a.txt" => "one", "overrides/b.txt" => "b", "client-overrides/config/a.txt" => "two",
                   "server-overrides/s.txt" => "s", "overrides/mods/Hidden.JAR" => "jar" })
    dir = temp_data_dir
    found.extract_overrides(dir)
    assert_equal "two", File.read(File.join(dir, "config/a.txt"))
    assert_equal "b", File.read(File.join(dir, "b.txt"))
    refute File.exist?(File.join(dir, "s.txt"))
    assert_equal 1, found.override_jars
  end

  def test_an_entry_larger_than_it_says_stops_unpacking
    found = read({ "overrides/big" => "0" * 5_000_000 }, lie: { "overrides/big" => 10 })
    dir = temp_data_dir
    assert_match(/larger than it says/, assert_raises(MinePractice::ZipError) { found.extract_overrides(dir) }.message)
    assert_operator File.size(File.join(dir, "big")), :<=, 10
  end
end

class ContentApiTest < Minitest::Test
  include ContentFixtures
  include CliRunner

  Context = Struct.new(:stages) do
    def progress(stage:, **) = stages << stage
    def event(*, **) = nil
  end

  def setup
    @dir = temp_data_dir
    @responses = { "POST #{API}/version_files" => ->(body) { body["hashes"].filter_map { |h| @by_hash[h]&.then { |v| [h, v] } }.to_h } }
    @by_hash = {}
    @projects = {}
    @http = FakeHttp.new(@responses)
    @api = MinePractice::Api.new(http: @http, env: { "MINEPRACTICE_HOME" => @dir }, platform: LINUX, downloader: make_downloader(@http))
    installs = @installs = []
    @api.define_singleton_method(:install) { |version, _context, cancelled: nil, **options| installs << [version, options[:loader], cancelled] }
  end

  # An instance with Fabric, without installing anything.
  def fabric_instance(loader: "fabric")
    instances = MinePractice::Instances.new(MinePractice::Paths::Layout.new(root: @dir))
    made = instances.create(name: "modded", version: "1.21.4")
    instances.set_loader(made.id, { "type" => loader, "version" => "1" }, folder: "own")
    made.id
  end

  def mods_dir(id = "modded") = File.join(@dir, "instances", id, "game", "mods")
  def files(id = "modded") = Dir.exist?(mods_dir(id)) ? Dir.children(mods_dir(id)).sort : []

  # A project on the fake Modrinth with one version. +needs+: [[type, project, version or nil]].
  def project(id, title: id.capitalize, version: "#{id}-1", needs: [], loaders: ["fabric"], type: "release", list: true)
    body = "jar of #{version}"
    url = "https://cdn.modrinth.com/#{version}.jar"
    data = { "id" => version, "project_id" => id, "version_number" => "1.0", "version_type" => type, "loaders" => loaders,
             "game_versions" => ["1.21.4"], "dependencies" => needs.map { |t, p, v| { "dependency_type" => t, "project_id" => p, "version_id" => v } },
             "files" => [{ "url" => url, "filename" => "#{version}.jar", "primary" => true, "hashes" => hashes(body), "size" => body.bytesize }] }
    @responses[url] = body
    @responses["#{API}/version/#{version}"] = data
    @by_hash[Digest::SHA1.hexdigest(body)] = data
    @responses["#{API}/project/#{id}"] = @projects[id] = { "id" => id, "title" => title, "project_type" => "mod" }
    versions(id, list ? [data] : [])
    data
  end

  def versions(id, list, loaders: ["fabric"])
    query = URI.encode_www_form(game_versions: '["1.21.4"]', loaders: JSON.generate(loaders))
    @responses["#{API}/project/#{id}/version?#{query}"] = list
  end

  # Modrinth's answer for any list of ids.
  def answer_projects
    all = @projects
    @http.define_singleton_method(:get_json) do |url|
      next super(url) unless url.start_with?("#{API}/projects?")

      JSON.parse(URI.decode_www_form(URI(url).query).to_h.fetch("ids")).filter_map { |id| all[id] }
    end
  end

  def plan(project, **more) = @api.call("content.plan", { "id" => "modded", "project" => project, **more.transform_keys(&:to_s) })
  def install(project, **more) = @api.call("content.install", { "id" => "modded", "project" => project, **more.transform_keys(&:to_s) })
  def failure(code) = assert_raises(MinePractice::Error) { yield }.tap { |e| assert_equal code, e.code, e.message }

  def test_installs_a_mod_with_everything_it_needs_once
    fabric_instance
    project("menu", needs: [["required", "api", nil], ["required", "text", nil], ["optional", "extra", nil], ["embedded", "inside", nil]])
    project("text", needs: [["required", "api", nil], ["required", "menu", nil]])
    project("api")
    project("extra")
    answer_projects
    before = plan("menu")
    assert_equal %w[Menu Api Text], before[:additions].map { |a| a[:title] }
    assert_equal ["player", "dependency", "dependency"], before[:additions].map { |a| a[:from] }
    assert_equal "Menu", before[:additions][1][:needed_by]
    assert_equal [{ project: "extra", title: "Extra" }], before[:optional]
    assert_empty files

    install("menu")
    assert_equal %w[api-1.jar menu-1.jar text-1.jar], files
    list = @api.call("content.list", { "id" => "modded" })
    assert_equal %w[Menu Text], list[:mods].find { |m| m[:project] == "api" }[:needed_by]
    again = install("menu")
    assert_empty again[:additions]
    assert_empty Dir.glob(File.join(@dir, "versions", "content-tmp-*"))
  end

  def test_keeps_an_installed_dependency_and_says_when_another_version_was_wanted
    fabric_instance
    project("api")
    answer_projects
    install("api")
    project("menu", needs: [["required", "api", "api-9"]])
    result = install("menu")
    assert_equal [["Api", true]], result[:kept].map { |k| [k[:title], k[:other_version_wanted]] }
    assert_equal %w[api-1.jar menu-1.jar], files
  end

  def test_replaces_the_mod_with_another_version_of_it
    fabric_instance
    project("api")
    answer_projects
    install("api")
    project("api", version: "api-2")
    result = install("api")
    assert_equal ["Api"], result[:replaced].map { |r| r[:title] }
    assert_equal ["api-2.jar"], files
  end

  def test_a_missing_dependency_refuses_everything_and_names_who_wanted_it
    fabric_instance
    project("menu", needs: [["required", "api", nil]])
    project("api", list: false)
    answer_projects
    error = failure("no_fitting_version") { install("menu") }
    assert_match(/Api has no version for Minecraft 1.21.4 with Fabric, and Menu needs it/, error.message)
    assert_empty files
  end

  def test_refuses_mods_that_do_not_work_together_whichever_says_so
    fabric_instance
    project("one", needs: [["incompatible", "two", nil]])
    project("two")
    answer_projects
    install("two")
    failure("incompatible_mods") { install("one") }
    @api.call("content.remove", { "id" => "modded", "mod" => "two" })
    install("one")
    failure("incompatible_mods") { install("two") }
    assert_equal ["one-1.jar"], files
  end

  def test_a_failed_download_changes_nothing
    fabric_instance
    project("menu", needs: [["required", "api", nil]])
    project("api")
    answer_projects
    @responses["https://cdn.modrinth.com/api-1.jar"] = "something else"
    failure("download_failed") { install("menu") }
    assert_empty files
  end

  def test_quilt_prefers_its_own_mods_and_takes_fabric_ones
    fabric_instance(loader: "quilt")
    fabric = project("api", version: "api-f")
    quilt = project("api", version: "api-q", loaders: ["quilt"], type: "beta")
    answer_projects
    versions("api", [fabric, quilt], loaders: %w[quilt fabric])
    assert_equal "api-q.jar", plan("api")[:additions].first[:filename]
    versions("api", [fabric], loaders: %w[quilt fabric])
    assert_equal "api-f.jar", plan("api")[:additions].first[:filename]
  end

  def test_an_instance_without_a_loader_is_sent_to_prepare_for_mods
    MinePractice::Instances.new(MinePractice::Paths::Layout.new(root: @dir)).create(name: "modded", version: "1.21.4")
    failure("no_loader") { plan("menu") }
  end

  def test_lists_jars_added_by_hand_and_works_offline
    fabric_instance
    project("api")
    answer_projects
    FileUtils.mkdir_p(mods_dir)
    File.write(File.join(mods_dir, "renamed.jar"), "jar of api-1")
    File.write(File.join(mods_dir, "private.jar"), "nobody knows this")
    File.write(File.join(mods_dir, "notes.txt"), "not a mod")
    working = @responses.delete("POST #{API}/version_files")
    offline = @api.call("content.list", { "id" => "modded" })
    assert offline[:offline]
    assert_equal %w[private.jar renamed.jar], offline[:mods].map { |m| m[:title] }
    @responses["POST #{API}/version_files"] = working
    online = @api.call("content.list", { "id" => "modded" })
    refute online[:offline]
    assert_equal [["Api", "api"], ["private.jar", nil]], online[:mods].map { |m| [m[:title], m[:project]] }
    @responses.delete("POST #{API}/version_files")
    refute @api.call("content.list", { "id" => "modded" })[:offline], "nothing new to ask about"
  end

  def test_turns_a_mod_off_and_on_and_removes_it
    fabric_instance
    project("menu", needs: [["required", "api", nil]])
    project("api")
    answer_projects
    install("menu")
    off = @api.call("content.set_enabled", { "id" => "modded", "mod" => "API", "enabled" => false })
    assert_equal ["Menu"], off[:needed_by]
    assert_equal %w[api-1.jar.disabled menu-1.jar], files
    refute @api.call("content.list", { "id" => "modded" })[:mods].first[:enabled]
    @api.call("content.set_enabled", { "id" => "modded", "mod" => "api-1.jar", "enabled" => true })
    assert_equal %w[api-1.jar menu-1.jar], files
    assert_equal ["Menu"], @api.call("content.remove", { "id" => "modded", "mod" => "api" })[:needed_by]
    assert_equal ["menu-1.jar"], files
    failure("unknown_mod") { @api.call("content.remove", { "id" => "modded", "mod" => "../../x" }) }
  end

  def test_leaves_iris_to_the_shader_setting
    id = fabric_instance
    layout = MinePractice::Paths::Layout.new(root: @dir)
    MinePractice::Instances.new(layout).set_shader(id, { "type" => "iris", "version" => "1", "files" => ["iris.jar"] }, folder: "own")
    FileUtils.mkdir_p(mods_dir)
    File.write(File.join(mods_dir, "iris.jar"), "iris")
    failure("managed_by_shader") { @api.call("content.remove", { "id" => id, "mod" => "iris.jar" }) }
    assert_equal ["iris.jar"], files
  end

  # Iris versions on the fake Modrinth: +pins+ is number => the Sodium version it was made for.
  def iris(pins)
    entries = pins.map do |number, sodium|
      data = project(MinePractice::Modrinth::IRIS_ID, title: "Iris", version: "iris-#{number}",
                                                      needs: [["required", MinePractice::Modrinth::SODIUM_ID, sodium]])
      data.merge("version_number" => number)
    end
    entries.each { |e| @by_hash[Digest::SHA1.hexdigest("jar of #{e['id']}")] = e }
    query = URI.encode_www_form(game_versions: '["1.21.4"]', loaders: '["fabric"]')
    @responses["#{API}/project/iris/version?#{query}"] = entries
  end

  def put_mods(*versions)
    FileUtils.mkdir_p(mods_dir)
    versions.each { |v| File.write(File.join(mods_dir, "#{v}.jar"), "jar of #{v}") }
  end

  def prepare_iris(**more) = @api.call("instances.prepare_shaders", { "id" => "modded", "shader" => "iris", **more.transform_keys(&:to_s) })[:instance]

  def test_preparing_for_shaders_keeps_the_iris_and_sodium_a_pack_brought
    fabric_instance
    2.times { |n| project(MinePractice::Modrinth::SODIUM_ID, title: "Sodium", version: "sodium-#{n}") }
    iris("new" => "sodium-1", "old" => "sodium-0")
    answer_projects
    put_mods("iris-old", "sodium-0")
    shader = prepare_iris[:shader]
    assert_equal ["old", []], shader.values_at("version", "files")
    assert_equal %w[iris-old.jar sodium-0.jar], files
    assert_empty @installs
    @api.call("instances.update", { "id" => "modded", "shader" => nil })
    assert_equal %w[iris-old.jar sodium-0.jar], files, "they aren't ours to remove"

    prepare_iris
    @api.call("content.remove", { "id" => "modded", "mod" => "Iris" })
    assert_nil @api.call("instances.list")[:instances].first[:shader]
  end

  def test_preparing_for_shaders_replaces_them_when_a_version_is_chosen
    fabric_instance
    2.times { |n| project(MinePractice::Modrinth::SODIUM_ID, title: "Sodium", version: "sodium-#{n}") }
    iris("new" => "sodium-1", "old" => "sodium-0")
    answer_projects
    put_mods("iris-old", "sodium-0")
    prepare_iris(shader_version: "new")
    assert_equal %w[iris-new.jar sodium-1.jar], files
  end

  def test_preparing_for_shaders_picks_the_iris_made_for_the_sodium_that_is_there
    fabric_instance
    2.times { |n| project(MinePractice::Modrinth::SODIUM_ID, title: "Sodium", version: "sodium-#{n}") }
    iris("new" => "sodium-1", "old" => "sodium-0")
    answer_projects
    put_mods("sodium-0")
    assert_equal ["old", ["iris-old.jar"]], prepare_iris[:shader].values_at("version", "files")
    assert_equal %w[iris-old.jar sodium-0.jar], files
  end

  def test_search_asks_for_what_fits_the_instance
    fabric_instance
    query = URI.encode_www_form(query: "", facets: '[["project_type:mod"],["versions:1.21.4"],["categories:fabric"]]', index: "downloads",
                                offset: 0, limit: 20)
    @responses["#{API}/search?#{query}"] = { "total_hits" => 1, "hits" => [{ "project_id" => "api", "title" => "Api", "downloads" => 5 }] }
    found = @api.call("content.search", { "type" => "mod", "instance" => "modded" })
    assert_equal [1, "Api", false], [found[:total], found[:results][0][:title], found[:results][0][:installed]]
    failure("invalid_request") { @api.call("content.search", { "type" => "plugin" }) }
    failure("invalid_request") { @api.call("content.search", { "type" => "mod", "limit" => 1000 }) }
  end

  # --- mp mods and mp modpacks ---

  def test_mp_adds_lists_switches_and_removes_mods
    fabric_instance
    project("menu", title: "Mod Menu", needs: [["required", "api", nil], ["optional", "extra", nil]])
    project("api", title: "Fabric API")
    project("extra")
    answer_projects
    status, out, err = mp(@api, "mods", "add", "modded", "menu")
    assert_equal [0, "Added Mod Menu and Fabric API to modded\n"], [status, out]
    assert_match(/^\+ Fabric API 1\.0 .*needed by Mod Menu$/, err)
    assert_match(/Goes well with Extra/, err)
    assert_match(/already has menu/, mp(@api, "mods", "add", "modded", "menu")[1])

    _, out, err = mp(@api, "mods", "disable", "modded", "fabric-api")
    assert_equal "Fabric API is off\n", out
    assert_match(/Mod Menu needed Fabric API/, err)
    assert_match(/^Fabric API .*\(off\)$/, mp(@api, "mods", "list", "modded")[1])
    assert_equal 0, mp(@api, "mods", "remove", "modded", "mod menu")[0]
    assert_equal ["api-1.jar.disabled"], files
    assert_equal 1, mp(@api, "mods", "remove", "modded", "nope")[0]
    assert_equal 2, mp(@api, "mods", "add", "modded")[0]
  end

  def test_mp_asks_in_a_terminal_when_a_mod_brings_others
    fabric_instance
    project("menu", needs: [["required", "api", nil]])
    project("api")
    answer_projects
    status, = mp(@api, "mods", "add", "modded", "menu", tty: true, keys: %i[down enter])
    assert_equal 1, status
    assert_empty files
    assert_equal 0, mp(@api, "mods", "add", "modded", "menu", tty: true, keys: %i[enter])[0]
    assert_equal %w[api-1.jar menu-1.jar], files
  end

  def test_mp_imports_a_pack_from_a_file
    serve_pack_files("a.jar", "o.jar")
    file = pack({ "overrides/mods/own.jar" => "inside" },
                files: [pack_file("mods/a.jar"), pack_file("mods/o.jar", env: { "client" => "optional" })])
    status, out, err = mp(@api, "modpacks", "import", file, "--name", "Mine")
    assert_equal [0, "Imported Mine (id mine, Minecraft 1.21.4)\n"], [status, out]
    assert_match(/1 of the pack's mods came inside it/, err)
    assert_match(%r{Optional files left out: mods/o\.jar}, err)
    assert_equal 0, mp(@api, "modpacks", "import", file, "--with-optional")[0]
    assert_equal %w[a.jar o.jar own.jar], files("test-pack")
    assert_equal 1, mp(@api, "modpacks", "import", "/nowhere.mrpack")[0]
    assert_equal 2, mp(@api, "modpacks", "import")[0]
  end

  # --- Modpacks ---

  def serve_pack_files(*names) = names.each { |n| @responses["https://cdn.modrinth.com/data/AAA/versions/v1/#{n}"] = JAR }

  def no_instance_left
    assert_empty @api.call("instances.list")[:instances]
    assert_empty Dir.children(File.join(@dir, "instances"))
  end

  def test_imports_a_pack_as_a_new_instance
    serve_pack_files("a.jar", "o.jar")
    file = pack({ "overrides/config/a.txt" => "settings", "overrides/mods/own.jar" => "inside" },
                files: [pack_file("mods/a.jar"), pack_file("mods/o.jar", env: { "client" => "optional" })])
    looked = @api.call("modpack.inspect", { "file" => file })
    assert_equal ["Fabric 0.16.9", 1, 1], [looked[:loader]["name"], looked[:files], looked[:override_jars]]
    assert_equal ["mods/o.jar"], looked[:optional].map { |o| o[:path] }

    context = Context.new([])
    made = @api.call("modpack.import", { "file" => file }, context)[:instance]
    assert_equal ["Test pack", "1.21.4", "own"], [made[:name], made[:version], made[:folder]]
    assert_equal "fabric", made[:loader]["type"]
    assert_equal %w[a.jar own.jar], files("test-pack")
    assert_equal "settings", File.read(File.join(made[:game_dir], "config", "a.txt"))
    assert_includes context.stages, "overrides"
    assert_equal ["1.21.4", { "type" => "fabric", "version" => "0.16.9" }], @installs.first.first(2)
    list = @api.call("content.list", { "id" => made[:id] })
    assert_equal "Test pack", list[:pack]["name"]
    assert_equal %w[pack pack], list[:mods].map { |m| m[:from] }

    again = @api.call("modpack.import", { "file" => file, "optional" => ["mods/o.jar"] })[:instance]
    assert_equal "Test pack 2", again[:name]
    assert_equal %w[a.jar o.jar own.jar], files(again[:id])
  end

  def test_a_pack_from_modrinth_is_downloaded_once
    serve_pack_files("a.jar")
    body = File.binread(pack)
    @responses["#{API}/project/packy"] = { "id" => "PPP", "title" => "Packy", "project_type" => "modpack" }
    @responses["https://cdn.modrinth.com/p.mrpack"] = body
    @responses["#{API}/project/PPP/version"] = [{ "id" => "p1", "project_id" => "PPP", "version_type" => "release", "files" => [
      { "url" => "https://cdn.modrinth.com/p.mrpack", "filename" => "p.mrpack", "hashes" => hashes(body), "size" => body.bytesize }
    ] }]
    assert_equal "p1", @api.call("modpack.inspect", { "project" => "packy" })[:version_id]
    @api.call("modpack.import", { "project" => "packy", "name" => "Mine" })
    assert_equal 1, @http.requested.count("https://cdn.modrinth.com/p.mrpack")
    assert_empty Dir.children(File.join(@dir, "modpacks"))
    assert_equal "PPP", @api.call("content.list", { "id" => "mine" })[:pack]["project"]
    @responses["#{API}/project/PPP"] = { "id" => "PPP", "title" => "Packy", "project_type" => "mod" }
    failure("invalid_request") { @api.call("modpack.inspect", { "project" => "PPP" }) }
  end

  def test_a_failed_import_leaves_no_instance
    failure("download_failed") { @api.call("modpack.import", { "file" => pack }) }
    no_instance_left
    serve_pack_files("a.jar")
    lying = pack({ "overrides/x" => "0" * 1000 }, lie: { "overrides/x" => 1 })
    failure("bad_archive") { @api.call("modpack.import", { "file" => lying }) }
    no_instance_left
    in_the_way = pack({ "overrides/mods/a.jar/x" => "y" })
    failure("bad_modpack") { @api.call("modpack.import", { "file" => in_the_way }) }
    no_instance_left
  end

  def test_cancelling_an_import_leaves_no_instance
    serve_pack_files("a.jar")
    %w[downloading overrides].each do |stop_at|
      api = @api
      context = Context.new([])
      context.define_singleton_method(:progress) do |stage:, **|
        api.call("operations.cancel", { "operation" => "op" }) if stage == stop_at
      end
      failure("cancelled") { @api.call("modpack.import", { "file" => pack({ "overrides/x" => "y" }), "operation" => "op" }, context) }
      no_instance_left
    end
  end

  def test_a_taken_name_is_refused_before_anything_is_downloaded
    fabric_instance
    failure("invalid_request") { @api.call("modpack.import", { "file" => pack, "name" => "modded" }) }
    assert_empty @http.requested
  end

  def test_long_pack_names_are_cut
    serve_pack_files("a.jar")
    file = pack(name: "A" * 60)
    names = Array.new(2) { @api.call("modpack.import", { "file" => file })[:instance][:name] }
    assert_equal ["A" * 40, "#{'A' * 38} 2"], names
  end

  def test_old_leftovers_are_removed_and_recent_ones_kept
    serve_pack_files("a.jar")
    old, recent = %w[old new].map { |n| File.join(@dir, "instances", ".importing-#{n}").tap { |d| FileUtils.mkdir_p(d) } }
    File.utime(Time.now - 90_000, Time.now - 90_000, old)
    @api.call("modpack.import", { "file" => pack })
    refute File.exist?(old)
    assert File.exist?(recent)
  end
end

class CancelledDownloadTest < Minitest::Test
  def test_stops_and_keeps_nothing_half_done
    dir = temp_data_dir
    http = FakeHttp.new("https://x/a" => "aaaa")
    downloader = make_downloader(http).with_cancel(-> { true }).with_source(MinePractice::DownloadSource::BMCLAPI)
    assert_raises(MinePractice::CancelledError) { downloader.fetch_all([fake_download("https://x/a", File.join(dir, "a"), "aaaa")]) }
    refute File.exist?(File.join(dir, "a"))
  end

  # Serves at most +limit+ bytes per connection, then ends without an error, as real servers do.
  class ShortHttp < FakeHttp
    attr_reader :offsets

    def initialize(responses, limit)
      super(responses)
      @limit = limit
      @offsets = []
    end

    def download(url, io, offset: 0)
      @offsets << offset
      chunk = get(url).byteslice(offset, @limit).to_s
      io.write(chunk)
      yield chunk.bytesize
      offset.positive?
    end
  end

  def test_a_large_file_takes_as_many_connections_as_it_needs
    body = "0123456789abcdef" * (5 * 65_536) # 5 MB
    path = File.join(temp_data_dir, "big")
    http = ShortHttp.new({ "https://x/big" => body }, 1024 * 1024)
    seen = nil
    make_downloader(http).fetch_all([fake_download("https://x/big", path, body)], progress: ->(p) { seen = p })
    assert_equal body, File.binread(path)
    assert_equal (0...5).map { |n| n * 1024 * 1024 }, http.offsets
    assert_equal [body.bytesize, body.bytesize], [seen.bytes_done, seen.bytes_total]
  end

  def test_gives_up_when_a_file_stops_growing
    body = "x" * 100
    http = ShortHttp.new({ "https://x/a" => body }, 0)
    assert_raises(MinePractice::DownloadError) { make_downloader(http).fetch_all([fake_download("https://x/a", File.join(temp_data_dir, "a"), body)]) }
    assert_equal 2, http.offsets.size
  end

  def test_checks_sha512
    dir = temp_data_dir
    http = FakeHttp.new("https://x/a" => "aaaa")
    download = MinePractice::Download.new(url: "https://x/a", path: File.join(dir, "a"), sha512: "0" * 128)
    assert_raises(MinePractice::DownloadError) { make_downloader(http).fetch_all([download]) }
  end
end
