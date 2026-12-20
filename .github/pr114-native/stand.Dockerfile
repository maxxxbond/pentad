# Temporary test stand only. No checkout or GITHUB_TOKEN enters the image.
FROM docker.io/library/archlinux@sha256:02487d5634a88ef78f93874fa4008dfd60c20cd785cb7dccb0757b130cf49662
SHELL ["/bin/bash", "-eo", "pipefail", "-c"]
ARG TEST_UID
ARG TEST_GID
RUN printf '%s\n' 'Server = https://archive.archlinux.org/repos/2026/12/19/$repo/os/$arch' > /etc/pacman.d/mirrorlist && \
    pacman-key --init && pacman-key --populate archlinux && \
    pacman -Sy --noconfirm archlinux-keyring && \
    pacman -Syyuu --needed --noconfirm kwin qt6-base qt6-declarative qt6-tools qt6-svg qt6-wayland qt6-5compat qt6-multimedia \
      dbus fontconfig ttf-dejavu ttf-material-symbols-variable nodejs-lts-krypton python wayland-utils mesa git && \
    test "$(qmake6 -query QT_VERSION)" = '6.12.1'
COPY pentad.asc /tmp/install-pr114/pentad.asc
COPY pentad-quickshell-0.3.2-61201-x86_64.pkg.tar.zst* /tmp/install-pr114/
COPY Geist-Variable.ttf /usr/local/share/fonts/pr114/Geist-Variable.ttf
RUN cd /tmp/install-pr114 && \
    pkg=pentad-quickshell-0.3.2-61201-x86_64.pkg.tar.zst && \
    echo "3f009d981f42f7794ad6ddd8b5b88a21f3eaead765423efabd4f14f8d296aecd  $pkg" | sha256sum --check && \
    echo "c1b752fb051cb16568e191bd4e445787c622144b71d1a5cca5321ffa4562f1b6  $pkg.sig" | sha256sum --check && \
    test "$(gpg --batch --with-colons --show-keys pentad.asc | awk -F: '$1=="fpr" { print $10; exit }')" = '17F12EB62F7BC091FE25022500326A8AA7050737' && \
    gpg --batch --dearmor --output project.gpg pentad.asc && \
    gpgv --keyring "$PWD/project.gpg" "$pkg.sig" "$pkg" && \
    pacman-key --add pentad.asc && pacman-key --lsign-key 17F12EB62F7BC091FE25022500326A8AA7050737 && \
    pacman -U --noconfirm "$pkg" && \
    fc-cache -f && fc-match -f '%{family}\n' Geist | grep -qw Geist && \
    fc-match -f '%{family}\n' 'Material Symbols Rounded' | grep -Fq 'Material Symbols Rounded' && \
    test "$TEST_UID" -ge 1000 && test "$TEST_GID" -ge 1000 && \
    { getent group "$TEST_GID" >/dev/null || groupadd --gid "$TEST_GID" pr114; } && \
    { getent passwd "$TEST_UID" >/dev/null || useradd --uid "$TEST_UID" --gid "$TEST_GID" --no-create-home --home-dir /tmp/pr114 --shell /usr/bin/nologin pr114; } && \
    { grep -Eq '^[0-9a-f]{32}$' /etc/machine-id || dbus-uuidgen > /etc/machine-id; } && \
    dbus-uuidgen --ensure=/var/lib/dbus/machine-id && \
    mkdir -p /run/pr114/source /run/pr114/reports/checks /opt/pr114
