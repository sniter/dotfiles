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

## Wallust and XFCE (GTK3)

The `wallust` package generates Alacritty, tmux, Neovim, and GTK3 colors.
Run `wls` to generate them from the current XFCE wallpaper, or run
`wallust -s run /path/to/wallpaper` directly.

GTK3 colors are written to `~/.config/gtk-3.0/gtk.css`. Wallust owns this file;
customize `available/wallust/dot-config/wallust/templates/gtk3.css` instead.
The CSS overrides Adwaita colors for widgets and the XFCE panel while retaining
the theme's layout. Use the panel's system background style to allow the CSS
background to show.

Restart GTK3 applications to load regenerated CSS. Run `xfce4-panel -r` to
restart the panel, or log out and back in to refresh the whole session.
GTK2/GTK4 applications and XFWM window borders use separate themes.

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
