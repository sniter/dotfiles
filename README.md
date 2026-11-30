# Dotfiles

## Niri, DMS, and local scripts (GNU Stow)

The `niri`, `dms`, and `local-bin` packages manage `~/.config/niri`,
`~/.config/dms`, and `~/.local/bin`, respectively. From this repository:

```shell
stow --dotfiles -d available -t "$HOME" niri dms local-bin
```

On a new machine, move any existing files at those paths to a backup before
stowing. Script executable permissions are preserved. Changes DMS writes to its
settings or the Niri configuration are reflected in this repository.

## NixOS (Flakes)

### First-time setup

Clone the dotfiles, then bootstrap with flakes enabled on-the-fly:

```shell
git clone <repo> ~/dotfiles
sudo nixos-rebuild switch \
  --flake ~/dotfiles/nixos#nixos \
  --extra-experimental-features "nix-command flakes"
```

After this, flakes are enabled system-wide. Subsequent rebuilds:

```shell
sudo nixos-rebuild switch --flake ~/dotfiles/nixos
```

### Remove old generations

Remove old generations, keep last N days

```shell
sudo nix-collect-garbage --delete-older-than 7d
```

Or delete ALL old generations, keeping only the current one

```shell
sudo nix-collect-garbage -d
```

### SSH Keys

```shell
make ssh
```

Works with GNU Make and BSD Make (including FreeBSD). To override the key comment,
use `make ssh GIT_EMAIL=you@example.com`.

Outputs public keys — paste each into the respective account settings:
- GitHub: Settings → SSH and GPG keys → New SSH key
- Codeberg: Settings → SSH / GPG Keys

### OneDrive sync (rclone)

```shell
# 1. Configure remote (interactive, one-time)
rclone config   # name: onedrive · type: Microsoft OneDrive · personal account

# 2. Initial baseline sync (one-time per folder)
rclone bisync ~/Music onedrive:Music --resync --create-empty-src-dirs
rclone bisync ~/Pictures onedrive:Pictures --resync --create-empty-src-dirs

# 3. Enable auto-sync timers
systemctl --user enable --now rclone-bisync-music.timer rclone-bisync-pictures.timer
```

---

## Mac OS

### Prerequisitives

#### Command Line Developer Tools

```shell
xcode-select --install
```

#### Package manager 

* [Homebrew](https://brew.sh/) (for up-to-date Mac OS)
* [Macports](https://www.macports.org/install.php) (if homebrew is not a choice)

#### Setup

```shell
# In case Homebrew
make mac/brew

# In case Macports
make mac/ports
```

## Linux 

```shell
make 
```

## WSL 

```shell
sudo zypper install  zsh tmux neovim helix stow git lazygit bat eza fd fzf jq ripgrep curl wget aria2 
```

### Additional setup

- [Coursier](https://get-coursier.io/docs/cli-installation)
