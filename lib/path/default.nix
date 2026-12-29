{ inputs, ... }:
{
  # A file of this flake by its path from the root, such as a SOPS file.
  getFile = path: "${inputs.self}/${path}";
}
