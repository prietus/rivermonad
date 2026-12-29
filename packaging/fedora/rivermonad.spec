# Haskell packaging guidelines:
# https://docs.fedoraproject.org/en-US/packaging-guidelines/Haskell/

%global pkg_name rivermonad
%global pkgver %{pkg_name}-%{version}
%bcond_without tests
%{?haskell_setup}

Name:           %{pkg_name}
Version:        0.10.2
Release:        1%{?dist}
Summary:        Xmonad-style tiling window manager for the river Wayland compositor

License:        BSD-3-Clause
URL:            https://github.com/prietus/rivermonad
Source0:        %{url}/archive/v%{version}/%{pkgver}.tar.gz

BuildRequires:  ghc-rpm-macros
BuildRequires:  ghc-Cabal-devel
BuildRequires:  ghc-base-devel
BuildRequires:  ghc-binary-devel
BuildRequires:  ghc-bytestring-devel
BuildRequires:  ghc-containers-devel
BuildRequires:  ghc-directory-devel
BuildRequires:  ghc-filepath-devel
BuildRequires:  ghc-mtl-devel
BuildRequires:  ghc-network-devel
BuildRequires:  ghc-process-devel
BuildRequires:  ghc-text-devel
BuildRequires:  ghc-unix-devel
%if %{with ghc_prof}
BuildRequires:  ghc-base-prof
BuildRequires:  ghc-binary-prof
BuildRequires:  ghc-bytestring-prof
BuildRequires:  ghc-containers-prof
BuildRequires:  ghc-directory-prof
BuildRequires:  ghc-filepath-prof
BuildRequires:  ghc-mtl-prof
BuildRequires:  ghc-network-prof
BuildRequires:  ghc-process-prof
BuildRequires:  ghc-text-prof
BuildRequires:  ghc-unix-prof
%endif
BuildRequires:  pkgconfig(xkbcommon)
BuildRequires:  pkgconfig(pangocairo)
BuildRequires:  desktop-file-utils

# ~/.config/rivermonad/rivermonad.hs is compiled at run time with ghc,
# against the library (like xmonad).
Requires:       ghc-%{name}-devel%{?_isa} = %{version}-%{release}
Requires:       river >= 0.4
Recommends:     foot
Recommends:     fuzzel
Recommends:     kanshi
Recommends:     libnotify
Suggests:       rivermonad-dotfiles

%description
rivermonad brings xmonad's model (StackSet, layouts, manage hooks and a
Haskell configuration file) to Wayland. It runs as the window manager
process of river >= 0.4 and talks to it through the
river-window-management-v1 protocol, implemented in pure Haskell.

This package also installs a "river + rivermonad" session for display
managers.


%package dotfiles
Summary:        A complete river + rivermonad desktop
BuildArch:      noarch
Requires:       %{name} = %{version}-%{release}
Requires:       waymobar >= 0.7.0
Requires:       bgmonad
Requires:       hasklets >= 0.1.10.0
Requires:       shotlet >= 0.1.3
# Lock screen, idle, Super+Shift+L.
Requires:       locklet >= 0.2.1
Requires:       spacelet
# The dock, at the left edge.
Requires:       docklet
Requires:       rivernify
Requires:       themelet
# Fedora retired polkit-gnome; mate-polkit is the same GTK agent.
Requires:       mate-polkit
Requires:       cliphist
Requires:       gammastep
Requires:       geoclue2
Requires:       foot
Requires:       fuzzel
# Configured too (~/.config/mako), for notifications without rivernify.
Suggests:       mako
Requires:       kanshi
Requires:       libnotify
# shot, screenrec
Requires:       grim
Requires:       slurp
Requires:       swappy
Requires:       wl-clipboard
Requires:       wf-recorder
# emoji
Requires:       wtype
Requires:       unicode-emoji
# Volume keys (wpctl).
Requires:       wireplumber
Requires:       xdg-desktop-portal-wlr
Requires:       xdg-desktop-portal-gtk
Requires:       rsms-inter-fonts
Requires:       google-noto-color-emoji-fonts
Requires:       material-symbols-rounded-fonts
# Ubuntu Mono derivative Powerline, the font of foot.ini.
Recommends:     powerline-fonts
# Location for the weather (rivermonad.hs starts its demo agent).
Recommends:     geoclue2
# Dark GTK themes set by rivermonad-setup (gsettings).
Recommends:     glib2
# `theme <accent>` draws again a wallpaper that was deleted.
Suggests:       gcc
Suggests:       ImageMagick
# The browser on Super+B.
Suggests:       firefox

%description dotfiles
The desktop of examples/dotfiles: the waymobar bar, the bgmonad living
wallpaper, hasklets widgets, shotlet screenshots, locklet, notifications,
a launcher and an emoji picker. A package does not write in your home, so
the files are installed in %{_datadir}/%{name}/dotfiles: run
rivermonad-setup as your user to copy them to ~/.config.


%package -n ghc-%{name}
Summary:        Haskell %{name} library

%description -n ghc-%{name}
This package provides the Haskell %{name} shared library.


%package -n ghc-%{name}-devel
Summary:        Haskell %{name} library development files
Provides:       ghc-%{name}-static = %{version}-%{release}
Provides:       ghc-%{name}-static%{?_isa} = %{version}-%{release}
%if %{defined ghc_version}
Requires:       ghc-compiler = %{ghc_version}
%endif
Requires:       ghc-%{name}%{?_isa} = %{version}-%{release}
Requires:       ghc-network-devel%{?_isa}
Requires:       pkgconfig(xkbcommon)
Requires:       pkgconfig(pangocairo)

%description -n ghc-%{name}-devel
This package provides the Haskell %{name} library development files,
needed to compile the rivermonad configuration.


%if %{with haddock}
%package -n ghc-%{name}-doc
Summary:        Haskell %{name} library documentation
BuildArch:      noarch
Requires:       ghc-filesystem

%description -n ghc-%{name}-doc
This package provides the Haskell %{name} library documentation.
%endif


%if %{with ghc_prof}
%package -n ghc-%{name}-prof
Summary:        Haskell %{name} profiling library
Requires:       ghc-%{name}-devel%{?_isa} = %{version}-%{release}
Supplements:    (ghc-%{name}-devel and ghc-prof)

%description -n ghc-%{name}-prof
This package provides the Haskell %{name} profiling library.
%endif


%prep
%autosetup -n %{pkgver}
# geoclue's demo agent is in libexec on Fedora.
sed -i 's|/usr/lib/geoclue-2.0/demos/agent|%{_libexecdir}/geoclue-2.0/demos/agent|' \
  examples/dotfiles/config/rivermonad/rivermonad.hs
# The polkit agent: mate-polkit, also in libexec.
sed -i -e 's|/usr/lib/polkit-gnome/polkit-gnome-authentication-agent-1|%{_libexecdir}/polkit-mate-authentication-agent-1|' \
  -e 's|polkit-gnome-authentication-agent-1|polkit-mate-authentication-agent-1|' \
  examples/dotfiles/config/rivermonad/rivermonad.hs


%build
%ghc_lib_build


%install
%ghc_lib_install

install -Dpm 0755 contrib/session/river-session %{buildroot}%{_bindir}/river-session
install -Dpm 0755 contrib/session/init %{buildroot}%{_datadir}/%{name}/init
mkdir -p %{buildroot}%{_datadir}/wayland-sessions
sed 's|@BINDIR@|%{_bindir}|' contrib/session/rivermonad.desktop \
  > %{buildroot}%{_datadir}/wayland-sessions/%{name}.desktop

# rivermonad-dotfiles. The build scripts compile against a source
# checkout; with the packaged libraries plain ghc is used.
mkdir -p %{buildroot}%{_datadir}/%{name}/dotfiles
cp -pr examples/dotfiles/config examples/dotfiles/local \
  %{buildroot}%{_datadir}/%{name}/dotfiles/
rm %{buildroot}%{_datadir}/%{name}/dotfiles/config/{rivermonad,waymobar,bgmonad}/build
install -Dpm 0755 examples/dotfiles/install.sh %{buildroot}%{_bindir}/rivermonad-setup


%check
%if %{with tests}
%cabal_test
%endif
desktop-file-validate %{buildroot}%{_datadir}/wayland-sessions/%{name}.desktop


%files
%license LICENSE
%doc README.md examples/dotfiles
%{_bindir}/%{name}
%{_bindir}/river-session
%{_datadir}/%{name}/init
%{_datadir}/%{pkgver}/
%{_datadir}/wayland-sessions/%{name}.desktop


%files dotfiles
%license LICENSE
%doc examples/dotfiles/README.md
%{_bindir}/rivermonad-setup
%{_datadir}/%{name}/dotfiles/


%files -n ghc-%{name} -f ghc-%{name}.files
%license LICENSE


%files -n ghc-%{name}-devel -f ghc-%{name}-devel.files


%if %{with haddock}
%files -n ghc-%{name}-doc -f ghc-%{name}-doc.files
%license LICENSE
%endif


%if %{with ghc_prof}
%files -n ghc-%{name}-prof -f ghc-%{name}-prof.files
%endif


%changelog
* Tue Dec 29 2026 Carlos Prieto Ortiz <prietus@live.com> - 0.10.2-1
- A click on a window gives it the keyboard even when it already counts as
  focused; the focus comes back after unlocking, and after a panel took it

* Mon Dec 28 2026 Carlos Prieto Ortiz <prietus@live.com> - 0.10.1-1
- The configuration is compiled again after a new rivermonad is installed,
  and when its build does not start; the default one is the last resort

* Mon Dec 28 2026 Carlos Prieto Ortiz <prietus@live.com> - 0.10.0-1
- Gestures on a touchscreen (touchBindings): swipes with several fingers,
  from an edge of the screen, pinches; needs river_touch_gestures_v1
  (river-fx)
- rivermonad-dotfiles: touch gestures, the brightness keys of a laptop and
  a kanshi profile for the GPD Pocket 4

* Sun Dec 06 2026 Carlos Prieto Ortiz <prietus@live.com> - 0.9.0-1
- IPC: the action SetEffects changes the effects of river-fx while running
  (ResetEffects undoes it), and the state says whether the compositor is
  river-fx and the effects in force ("fx")
- rivermonad-dotfiles: themelet, a window for the accent colour and the
  look of the windows (Super+Ctrl+T, the palette of the side panel); the
  look is now a few named lines of rivermonad.hs, which themelet rewrites

* Sat Dec 05 2026 Carlos Prieto Ortiz <prietus@live.com> - 0.8.0-1
- Windows that want attention, on river-fx 0.5.2.fx6 (river-fx-v1 version
  7): a window whose client rang the system bell or asked for it to be
  activated is urgent until it gets the focus; "urgent" in the IPC state;
  Rivermonad.Hooks.UrgencyHook (focusUrgent, withUrgencyHook)
- rivermonad-dotfiles: the bar marks such a window and its workspace in
  red (waymobar 0.7.0), Super+U goes to it

* Sat Dec 05 2026 Carlos Prieto Ortiz <prietus@live.com> - 0.7.7-1
- rivermonad-dotfiles: waymobar 0.6.0's compact widgets (a click shows the
  figure), a drawer for CPU, memory and battery, the phase of the moon on
  clear nights and the side panel as a tab; the clock opens the
  notification centre and the bell leaves the bar

* Fri Dec 04 2026 Carlos Prieto Ortiz <prietus@live.com> - 0.7.6-1
- rivermonad-dotfiles: rivernify for the notifications and their centre (a
  click on the clock or the bell of the bar, the top-right hot corner; a
  dot on the workspaces with notifications waiting); mako stays configured
  and is no longer required

* Fri Dec 04 2026 Carlos Prieto Ortiz <prietus@live.com> - 0.7.5-1
- The session stops restarting rivermonad when river is gone: after a
  crash of river the loop went on, against the next session
- Ubuntu: packaging/ubuntu/build-desktop.sh builds and installs the desktop

* Fri Dec 04 2026 Carlos Prieto Ortiz <prietus@live.com> - 0.7.4-1
- rivermonad-dotfiles: the docklet dock, a side panel in the bar (accent
  colour, rebuild, lock, log out, reboot, power off) in place of its log
  out button, the applications grid, and a wallpaper for each accent
- rivermonad-dotfiles: on river-fx the pills of the bar and the hasklets
  cards are glass, the cards with a shadow; rivermonad-setup leaves them
  opaque on plain river
- rivermonad-dotfiles: mate-polkit as the polkit agent (Fedora retired
  polkit-gnome, and the agent was looked for in /usr/lib)
- rivermonad-setup: the files it copies are new, so a configuration
  compiled before is compiled again

* Tue Dec 01 2026 Carlos Prieto Ortiz <prietus@live.com> - 0.7.3-1
- rivermonad-dotfiles: `theme` also sets the accent of shotlet (it needs
  shotlet 0.1.3), and no longer suggests sudo for the folder icons when
  mochawaita gives the user folders in their accent

* Mon Nov 30 2026 Carlos Prieto Ortiz <prietus@live.com> - 0.7.2-1
- rivermonad-dotfiles: `theme <accent>` changes the accent colour of the
  whole desktop (rivermonad, waymobar, hasklets, locklet, foot, fuzzel,
  mako, GTK with Mochawaita, wallpaper) between the fourteen of Catppuccin
  Mocha; `theme pick` offers them in fuzzel. It needs hasklets 0.1.10.0
  and locklet 0.2.1
- rivermonad-setup copies local/share/* to ~/.local/share/

* Mon Nov 30 2026 Carlos Prieto Ortiz <prietus@live.com> - 0.7.1-1
- doFloatAtTextCursor: a manage hook that floats a window next to the text
  cursor of the window you are typing in, for the windows of an input
  method that are ordinary windows (the emoji list of IBus). It needs
  river-fx 0.5.2.fx4 (river-fx-v1 version 6); centred otherwise

* Sat Nov 28 2026 Carlos Prieto Ortiz <prietus@live.com> - 0.7.0-1
- Rivermonad.Layout.Tabbed: one window at a time under a bar of tabs with
  their titles (drawn with pango and cairo, a new dependency)
- Rivermonad.Actions.DynamicWorkspaces and DynamicProjects: workspaces
  made and removed as you go, and a workspace per project with its
  directory and start hook
- Rivermonad.Hooks.PositionStoreHooks: floating windows open where the
  last one of their application was left
- Rivermonad.Layout.Dwindle, Spiral and Accordion
- Dotfiles: screen sharing offers screens and single windows in fuzzel

* Thu Nov 26 2026 Carlos Prieto Ortiz <prietus@live.com> - 0.6.3-1
- A cheat sheet of the default keys in a menu, on mod-shift-/ (mod-?);
  with NamedActions it also lists your own keys
- Rivermonad.Actions.WithAll: sinkAll, killAll, withAll

* Thu Nov 26 2026 Carlos Prieto Ortiz <prietus@live.com> - 0.6.2-1
- More effects on river-fx: the look of the blur (fxBlurParams), an
  opacity per application (fxOpacityRules), a glow around the focused
  window (fxFocusedShadowColor), dimmed unfocused windows (fxInactiveDim),
  blur behind menus (fxPopupBlur), fades for layer surfaces (leFade),
  windows that shrink as they close (animCloseScale) and cross-fade when
  they change size (animResizeFade)

* Thu Nov 26 2026 Carlos Prieto Ortiz <prietus@live.com> - 0.6.1-1
- Effects for layer surfaces on river-fx (fxLayers): rounded corners, blur
  and shadows for bars, launchers and desktop widgets, by namespace

* Thu Nov 26 2026 Carlos Prieto Ortiz <prietus@live.com> - 0.6.0-1
- Effects on river-fx (river drawn with SceneFX): rounded corners,
  translucent windows and blur (effects = Just def), shadows drawn by the
  compositor, and fades when windows appear, close and change workspace.
  Nothing changes on plain river

* Wed Nov 25 2026 Carlos Prieto Ortiz <prietus@live.com> - 0.5.0-1
- Animations: windows slide to their place when the layout changes and
  workspaces slide in and out (animations = Just def)

* Mon Nov 23 2026 Carlos Prieto Ortiz <prietus@live.com> - 0.4.5-1
- rivermonad-dotfiles: the top-left hot corner opens spacelet's overview

* Mon Nov 23 2026 Carlos Prieto Ortiz <prietus@live.com> - 0.4.4-1
- rivermonad-dotfiles: spacelet, the overview of the workspaces (Super+A)

* Mon Nov 23 2026 Carlos Prieto Ortiz <prietus@live.com> - 0.4.3-1
- IPC: the state lists every window (for task bars); FocusWindow brings a
  minimised window to the current workspace
- rivermonad-dotfiles: waymobar 0.5.0's task bar

* Mon Nov 23 2026 Carlos Prieto Ortiz <prietus@live.com> - 0.4.2-1
- rivermonad-dotfiles: clipboard history (cliphist, Super+C) and a night
  light (gammastep located by GeoClue, Super+Shift+N)

* Mon Nov 23 2026 Carlos Prieto Ortiz <prietus@live.com> - 0.4.1-1
- rivermonad-dotfiles: waymobar 0.4.0's notifications widget and on-screen
  display; mako's "do not disturb" mode

* Mon Nov 23 2026 Carlos Prieto Ortiz <prietus@live.com> - 0.4.0-1
- IPC: workspaces, the focused window, layout messages, windows by app id,
  title or identifier, Spawn, and named actions (ipcActions, "Actions")
- addDescrKeysP registers every described key as an IPC action
- rivermonad-dotfiles starts a polkit agent (polkit-gnome)

* Mon Nov 23 2026 Carlos Prieto Ortiz <prietus@live.com> - 0.3.0-2
- rivermonad-dotfiles subpackage, as in the Arch PKGBUILD

* Sun Nov 22 2026 Carlos Prieto Ortiz <prietus@live.com> - 0.3.0-1
- 25 new contrib modules: WindowGo, WindowBringer, Navigation2D, Minimize,
  CopyWindow, SpawnOn, UpdatePointer, MostRecentlyUsed, Submap, RefocusLast,
  OnPropertyChange, WorkspaceHistory, WindowSwallowing, NamedActions, Dmenu,
  BinarySpacePartition, TwoPane, Magnifier, Maximize, LimitWindows,
  MultiToggle, CenteredIfSingle, CenteredMaster
- examples/dotfiles use them; rivermonad-setup sets dark GTK themes

* Sat Nov 14 2026 Carlos Prieto Ortiz <prietus@live.com> - 0.2.0-1
- IPC "Windows" request; new floats bigger than the screen are shrunk
- examples/dotfiles: bgmonad, hasklets, shotlet, waymobar calendar; rivermonad-setup

* Mon Nov 09 2026 Carlos Prieto Ortiz <prietus@live.com> - 0.1.0-1
- First release
