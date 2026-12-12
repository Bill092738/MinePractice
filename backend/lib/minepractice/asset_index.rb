# frozen_string_literal: true

require "fileutils"
require_relative "downloader"

module MinePractice
  # A version's asset index (assets/indexes/<id>.json): every sound, language
  # file and texture outside the jar, stored by hash under assets/objects.
  #
  # Versions before 1.7.10 expect the files under their real names instead:
  # "virtual" indexes are copied to assets/virtual/<id>, and "map_to_resources"
  # (before 1.6) into the game folder's resources/.
  class AssetIndex
    OBJECTS_URL = "https://resources.download.minecraft.net/"

    def initialize(id, data)
      @id = id
      @data = data
    end

    attr_reader :id

    def virtual? = @data["virtual"] == true
    def map_to_resources? = @data["map_to_resources"] == true

    def objects = @data.fetch("objects", {})

    def downloads(layout)
      objects.values.map do |object|
        hash = object.fetch("hash")
        Download.new(url: "#{OBJECTS_URL}#{hash[0, 2]}/#{hash}", path: layout.asset_object(hash),
                     sha1: hash, size: object["size"])
      end
    end

    # The folder the game's ${game_assets} placeholder points to, used by old versions.
    def game_assets_dir(layout) = virtual? ? layout.virtual_assets(id) : layout.assets

    # Copies objects to their real names where old versions look for them.
    def place_legacy_files(layout, game_dir)
      targets = []
      targets << layout.virtual_assets(id) if virtual?
      targets << File.join(game_dir, "resources") if map_to_resources?
      targets.each do |root|
        objects.each do |name, object|
          target = File.join(root, name)
          next if File.file?(target) && File.size(target) == object["size"]

          FileUtils.mkdir_p(File.dirname(target))
          FileUtils.cp(layout.asset_object(object.fetch("hash")), target)
        end
      end
    end
  end
end
