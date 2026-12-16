# Builds the packaging containers. Sourced by the build-*.sh, test-*.sh and
# icons/make-icons.sh scripts, which run on the host.

# docker_build TAG FOLDER builds the image from FOLDER's Dockerfile. Its base
# image comes from Docker Hub, or, if that fails, from Amazon's public copy of
# Docker's official images: Docker Hub has refused GitHub's runners before
# ("401 Unauthorized"), which stopped a release. The Dockerfiles take the
# registry as a build argument.
docker_build() {
  local tag=$1 folder=$2 registry
  for registry in docker.io/library public.ecr.aws/docker/library; do
    if docker build -q -t "$tag" --build-arg "REGISTRY=$registry" "$folder" >/dev/null; then
      return 0
    fi
    echo "could not build $tag with the base image from $registry" >&2
  done
  return 1
}
