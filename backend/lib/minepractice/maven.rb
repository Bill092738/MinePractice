# frozen_string_literal: true

module MinePractice
  # Maven coordinates, as used for library names in version files.
  module Maven
    module_function

    # "group:artifact:version[:classifier][@extension]" to the relative path in a
    # Maven repository, e.g. "org.lwjgl:lwjgl:3.3.3:natives-linux" to
    # "org/lwjgl/lwjgl/3.3.3/lwjgl-3.3.3-natives-linux.jar".
    def path(name)
      coordinates, extension = name.split("@", 2)
      group, artifact, version, classifier = coordinates.split(":")
      raise ArgumentError, "not a Maven name: #{name.inspect}" unless group && artifact && version

      file = [artifact, version, classifier].compact.join("-") + ".#{extension || 'jar'}"
      [*group.split("."), artifact, version, file].join("/")
    end
  end
end
