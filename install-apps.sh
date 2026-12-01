#!/usr/bin/env bash
# Installe / désinstalle des applications sur Chromebook (terminal Linux / Crostini)
# et installe le certificat RIDF_CA. Pas de Wi-Fi dans ce script.
#
# Usage (terminal Linux) :
#   bash install-apps.sh                     menu interactif (catégories dépliables)
#   bash install-apps.sh firefox vscode      installation de ces apps
#   bash install-apps.sh --min | --all       config minimum / toutes les apps
#   bash install-apps.sh --list              liste les apps disponibles
#   bash install-apps.sh --uninstall [-y]    désinstallation (apps, dépôts ajoutés, certificat)
# Options : --no-cert (ne pas installer le certificat)  --debug  -y/--yes
#
# Journal : install-apps.log à côté du script.
set -euo pipefail

# ====== CONFIG ================================================================
DEBUG=0
SILENT_APPS=""                      # ex. "firefox vscode thonny" pour installer sans menu
INSTALL_CERT=1
CERT_HOST="dl.20.doume.be/lycee/RIDF_CA.crt"   # cherché d'abord à côté du script (RIDF_CA.crt)
MIN_APPS=(wordcraft gridcraft deckcraft pdfcraft firefox)
ORG="storytold"

# clé|Titre affiché
CATEGORIES=(
  "bureau|Bureautique"
  "creation|Création (images, audio, vidéo, CAO)"
  "web|Navigateurs"
  "dev|Programmation"
  "sciences|Maths & sciences"
  "secu|Réseau & cybersécurité"
  "outils|Utilitaires"
)

# id|catégorie|description|méthode|argument
#   apt    -> paquets Debian (argument = liste de paquets)
#   craft  -> .deb de la dernière release GitHub $ORG/<id>
#   custom -> fonction inst_<id> (dépôt externe)
CATALOG=(
  "wordcraft|bureau|Traitement de texte (type Word)|craft|"
  "gridcraft|bureau|Tableur (type Excel)|craft|"
  "deckcraft|bureau|Présentations (type PowerPoint)|craft|"
  "pdfcraft|bureau|Lecture et édition de PDF|craft|"
  "libreoffice|bureau|Suite bureautique complète|apt|libreoffice libreoffice-l10n-fr"
  "texstudio|bureau|Éditeur LaTeX + distribution TeX Live|apt|texstudio texlive-latex-recommended texlive-lang-french"

  "photocraft|creation|Retouche photo par calques (type Photoshop)|craft|"
  "vectorcraft|creation|Dessin vectoriel (type Illustrator)|craft|"
  "filmcraft|creation|Montage vidéo (type Premiere Pro)|craft|"
  "lightcraft|creation|Développement de photos RAW (type Lightroom)|craft|"
  "effectcraft|creation|Effets visuels / animation|craft|"
  "designcraft|creation|Mise en page / design graphique|craft|"
  "figcraft|creation|Maquettes d'interfaces (type Figma)|craft|"
  "soundcraft|creation|Enregistrement et édition audio|craft|"
  "cadcraft|creation|Dessin technique 2D/3D (type AutoCAD)|craft|"
  "gimp|creation|GIMP, retouche d'images|apt|gimp"
  "inkscape|creation|Inkscape, dessin vectoriel|apt|inkscape"
  "krita|creation|Krita, peinture numérique|apt|krita"
  "audacity|creation|Audacity, édition audio|apt|audacity"
  "kdenlive|creation|Kdenlive, montage vidéo|apt|kdenlive"

  "firefox|web|Firefox ESR (français)|apt|firefox-esr firefox-esr-l10n-fr"
  "brave|web|Brave (dépôt officiel)|custom|"
  "librewolf|web|LibreWolf (Firefox durci, via extrepo)|custom|"
  "chromium|web|Chromium|apt|chromium chromium-l10n"

  "vscode|dev|Visual Studio Code (dépôt Microsoft)|custom|"
  "thonny|dev|Thonny, éditeur Python pour débuter (équivalent EduPython)|apt|thonny"
  "idle|dev|IDLE, éditeur Python officiel|apt|idle"
  "spyder|dev|Spyder, environnement Python scientifique|apt|spyder"
  "python|dev|Python 3 + pip + venv|apt|python3 python3-pip python3-venv"
  "git|dev|Git|apt|git"
  "build-essential|dev|Compilateurs C/C++ et make|apt|build-essential gdb"
  "nodejs|dev|Node.js + npm|apt|nodejs npm"
  "java|dev|JDK Java|apt|default-jdk"
  "sqlitebrowser|dev|DB Browser for SQLite (cours de bases de données)|apt|sqlitebrowser sqlite3"
  "geany|dev|Geany, éditeur léger|apt|geany"

  "pysci|sciences|NumPy, SciPy, Matplotlib, SymPy, Pandas, Jupyter|apt|python3-numpy python3-scipy python3-matplotlib python3-sympy python3-pandas jupyter-notebook"
  "octave|sciences|GNU Octave (calcul numérique, type Matlab)|apt|octave"
  "scilab|sciences|Scilab|apt|scilab"
  "wxmaxima|sciences|wxMaxima (calcul formel)|apt|wxmaxima"

  "nmap|secu|Nmap, scanner réseau|apt|nmap"
  "wireshark|secu|Wireshark, analyse de paquets|apt|wireshark"
  "tcpdump|secu|tcpdump + netcat|apt|tcpdump netcat-openbsd"
  "john|secu|John the Ripper (audit de mots de passe)|apt|john"

  "vlc|outils|Lecteur multimédia VLC|apt|vlc"
  "keepassxc|outils|Gestionnaire de mots de passe|apt|keepassxc"
  "7zip|outils|Archives 7z/zip/rar|apt|p7zip-full unzip"
  "htop|outils|Moniteur de processus|apt|htop"
)

# --- Découpage du catalogue ---------------------------------------------------
IDS=(); CATS=(); DESCS=(); METHS=(); PKGARGS=()
for _e in "${CATALOG[@]}"; do
  IFS='|' read -r _a _b _c _d _f <<< "$_e"
  IDS+=("$_a"); CATS+=("$_b"); DESCS+=("$_c"); METHS+=("$_d"); PKGARGS+=("${_f:-}")
done
N=${#IDS[@]}

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [ -w "$SCRIPT_DIR" ]; then LOG_FILE="$SCRIPT_DIR/install-apps.log"; else LOG_FILE="/tmp/install-apps.log"; fi
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/install-apps"
STATE_FILE="$STATE_DIR/installed.txt"
CERT_PEM="/usr/local/share/ca-certificates/RIDF_CA.crt"
REPO_FILES=(
  /etc/apt/sources.list.d/brave-browser-release.list
  /usr/share/keyrings/brave-browser-archive-keyring.gpg
  /etc/apt/sources.list.d/vscode.list
  /usr/share/keyrings/microsoft.gpg
)

# --- Arguments ----------------------------------------------------------------
MODE="install"; UNINSTALL_PICKED=0; ASSUME_YES=0; SEL_ALL=0; SEL_MIN=0; ARGS_APPS=()
usage() { sed -n '2,13p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; }
for a in "$@"; do
  case "$a" in
    --debug) DEBUG=1 ;;
    -y|--yes) ASSUME_YES=1 ;;
    --no-cert) INSTALL_CERT=0 ;;
    --uninstall) MODE="uninstall" ;;
    --list) MODE="list" ;;
    --all) SEL_ALL=1 ;;
    --min) SEL_MIN=1 ;;
    -h|--help) usage; exit 0 ;;
    -*) echo "Option inconnue : $a (voir --help)" >&2; exit 2 ;;
    *) ARGS_APPS+=("$a") ;;
  esac
done

if [ "$MODE" = "list" ]; then
  for c in "${CATEGORIES[@]}"; do
    echo -e "\e[1m${c#*|}\e[0m"
    for ((i=0;i<N;i++)); do
      [ "${CATS[i]}" = "${c%%|*}" ] && printf '  %-16s %s\n' "${IDS[i]}" "${DESCS[i]}"
    done
  done
  exit 0
fi

# --- Affichage : journal, messages, barre de progression ----------------------
if [ -t 1 ] && [ "$DEBUG" != 1 ]; then FANCY=1; else FANCY=0; fi
STEP_TOTAL=0; STEP_DONE=0; BAR_ON=0; LAST_LABEL=""; FAILED=()

log() {
  printf '[%s] %s\n' "$(date +%T)" "$*" >> "$LOG_FILE" 2>/dev/null || true
  if [ "$DEBUG" = 1 ]; then printf '\e[90m[debug] %s\e[0m\n' "$*" >&2; fi
}
clearline() { if [ "$FANCY" = 1 ] && [ "$BAR_ON" = 1 ]; then printf '\r\e[2K'; fi; }
bar() {
  LAST_LABEL="$1"; BAR_ON=1
  if [ "$FANCY" != 1 ]; then echo "[$STEP_DONE/$STEP_TOTAL] $1"; return 0; fi
  local w=28 pct=100 f i filled="" empty=""
  if [ "$STEP_TOTAL" -gt 0 ]; then pct=$(( STEP_DONE * 100 / STEP_TOTAL )); fi
  f=$(( pct * w / 100 ))
  for ((i=0;i<w;i++)); do if [ "$i" -lt "$f" ]; then filled+="█"; else empty+="░"; fi; done
  printf '\r\e[2K[\e[32m%s\e[0m%s] %3d%%  %s' "$filled" "$empty" "$pct" "$1"
}
redraw() { if [ "$FANCY" = 1 ] && [ "$BAR_ON" = 1 ]; then bar "$LAST_LABEL"; fi; }
tick() { STEP_DONE=$((STEP_DONE+1)); redraw; }
bar_end() { if [ "$FANCY" = 1 ] && [ "$BAR_ON" = 1 ]; then echo; fi; BAR_ON=0; }
msg() { clearline; echo -e "$*"; redraw; }
err() { clearline; echo -e "\e[31m$*\e[0m" >&2; log "ERREUR: $*"; redraw; }

# run cmd... : sortie -> journal ; erreurs affichées seulement en cas d'échec
run() {
  local rc=0 errf w; errf="$(mktemp)"
  log "RUN: $*"
  if [ "$DEBUG" = 1 ]; then
    set +e; "$@" 2>&1 | tee -a "$LOG_FILE"; rc=${PIPESTATUS[0]}; set -e
  else
    "$@" >>"$LOG_FILE" 2>"$errf" || rc=$?
    cat "$errf" >> "$LOG_FILE" 2>/dev/null || true
    if [ "$rc" -ne 0 ]; then
      err "Erreur (code $rc) : $*"
      if [ -s "$errf" ]; then clearline; sed 's/^/    /' "$errf" >&2; redraw; fi
    else
      w="$(grep -E '^(E|W):' "$errf" || true)"
      if [ -n "$w" ]; then clearline; echo "$w" | sed 's/^/    /' >&2; redraw; fi
    fi
  fi
  rm -f "$errf"; log "RC=$rc"
  return "$rc"
}

if [ "$(id -u)" -eq 0 ]; then SUDO=""; else SUDO="sudo"; fi
aptq() { run $SUDO env DEBIAN_FRONTEND=noninteractive apt-get -y -qq -o Dpkg::Use-Pty=0 "$@"; }
pkg_installed() { dpkg-query -W -f='${Status}' "$1" 2>/dev/null | grep -q "install ok installed"; }
confirm() {
  [ "$ASSUME_YES" = 1 ] && return 0
  [ -t 0 ] || { echo "Confirmation impossible sans terminal : ajoutez --yes." >&2; return 1; }
  local ans; read -r -p "$1 [o/N] " ans
  case "$ans" in o|O|y|Y|oui|yes) return 0 ;; *) return 1 ;; esac
}
record_pkgs() { # mémorise les paquets absents avant l'installation (pour la désinstallation)
  local p; mkdir -p "$STATE_DIR"; touch "$STATE_FILE"
  for p in "$@"; do
    if ! pkg_installed "$p" && ! grep -qx "$p" "$STATE_FILE"; then echo "$p" >> "$STATE_FILE"; fi
  done
}

# --- Vérification de l'environnement ------------------------------------------
if grep -q '^CHROMEOS_RELEASE' /etc/lsb-release 2>/dev/null; then
  echo "Vous êtes dans le shell ChromeOS. Lancez ce script dans le terminal Linux (Debian)." >&2; exit 1
fi
command -v apt-get >/dev/null 2>&1 || { echo "apt-get introuvable : script prévu pour Debian/Ubuntu (Crostini)." >&2; exit 1; }

{
  echo "================ $(date '+%F %T') ================"
  echo "args: $* | mode=$MODE debug=$DEBUG user=$(id -un) uid=$(id -u) bash=$BASH_VERSION"
} >> "$LOG_FILE" 2>/dev/null || true

# --- Menu à catégories dépliables ----------------------------------------------
# ↑/↓ déplacer · →/← déplier/replier · Espace cocher · a tout/rien · Entrée valider · q quitter
menu() {
  local nc=${#CATEGORIES[@]} n r t k key v ci
  local cur=0 open=-1 prev=0 CS=0 CT=0
  local -a sel=() RT=() RI=()
  for ((n=0;n<N;n++)); do sel[n]=0; done

  is_min() { local m; for m in "${MIN_APPS[@]}"; do [ "$m" = "$1" ] && return 0; done; return 1; }
  min_on() {
    local x
    for ((x=0;x<N;x++)); do
      if is_min "${IDS[x]}" && [ "${sel[x]}" -eq 0 ]; then return 1; fi
    done
    return 0
  }
  cat_stat() { # cat_stat index_catégorie -> CS (cochées) CT (total)
    local ck="${CATEGORIES[$1]%%|*}" x; CS=0; CT=0
    for ((x=0;x<N;x++)); do
      if [ "${CATS[x]}" = "$ck" ]; then CT=$((CT+1)); CS=$((CS+sel[x])); fi
    done
  }
  build() {
    local c x; RT=(m); RI=(0)
    for ((c=0;c<nc;c++)); do
      RT+=(c); RI+=("$c")
      if [ "$open" -eq "$c" ]; then
        for ((x=0;x<N;x++)); do
          if [ "${CATS[x]}" = "${CATEGORIES[c]%%|*}" ]; then RT+=(a); RI+=("$x"); fi
        done
      fi
    done
    RT+=(u); RI+=(0)
  }
  draw() {
    local rows mark line arrow
    build; rows=${#RT[@]}
    if [ "$cur" -ge "$rows" ]; then cur=$((rows-1)); fi
    if [ "$prev" -gt 0 ]; then printf '\e[%dA' "$prev"; fi
    for ((r=0;r<rows;r++)); do
      k=${RI[r]}
      case "${RT[r]}" in
        m) if min_on; then mark=x; else mark=" "; fi
           line="[$mark] \e[1mConfig minimum\e[0m \e[36m(${MIN_APPS[*]})\e[0m" ;;
        c) cat_stat "$k"
           if [ "$CS" -eq 0 ]; then mark=" "; elif [ "$CS" -eq "$CT" ]; then mark=x; else mark=-; fi
           if [ "$open" -eq "$k" ]; then arrow="▼"; else arrow="▶"; fi
           line="[$mark] $arrow \e[1m${CATEGORIES[k]#*|}\e[0m \e[36m($CS/$CT)\e[0m" ;;
        a) if [ "${sel[k]}" -eq 1 ]; then mark=x; else mark=" "; fi
           line="      [$mark] $(printf '%-16s' "${IDS[k]}") \e[36m${DESCS[k]}\e[0m" ;;
        u) if [ "$UNINSTALL_PICKED" -eq 1 ]; then mark=x; else mark=" "; fi
           line="[$mark] \e[1;31mDésinstaller tout\e[0m \e[36m(apps, dépôts ajoutés, certificat ; remplace l'installation)\e[0m" ;;
      esac
      if [ "$r" -eq "$cur" ]; then printf '\e[2K\e[7m>\e[0m %b\n' "$line"; else printf '\e[2K  %b\n' "$line"; fi
    done
    printf '\e[J'; prev=$rows
  }

  echo "Applications  (↑/↓ déplacer · →/← déplier · Espace cocher · a tout/rien · Entrée valider · q quitter)"
  printf '\e[?25l'
  trap 'printf "\e[?25h"' RETURN
  build; draw
  while true; do
    IFS= read -rsn1 key || break
    t=${RT[cur]}; k=${RI[cur]}
    case "$key" in
      $'\e') read -rsn2 -t 0.1 key || true
             case "$key" in
               '[A') cur=$(( (cur-1+${#RT[@]})%${#RT[@]} )) ;;
               '[B') cur=$(( (cur+1)%${#RT[@]} )) ;;
               '[C') if [ "$t" = c ]; then open=$k; fi ;;
               '[D') if [ "$t" = c ]; then
                       if [ "$open" -eq "$k" ]; then open=-1; fi
                     elif [ "$t" = a ]; then
                       for ((ci=0;ci<nc;ci++)); do [ "${CATEGORIES[ci]%%|*}" = "${CATS[k]}" ] && break; done
                       open=-1; build
                       for ((r=0;r<${#RT[@]};r++)); do
                         if [ "${RT[r]}" = c ] && [ "${RI[r]}" -eq "$ci" ]; then cur=$r; break; fi
                       done
                     fi ;;
             esac ;;
      ' ')  case "$t" in
              m) v=1; if min_on; then v=0; fi
                 for ((n=0;n<N;n++)); do if is_min "${IDS[n]}"; then sel[n]=$v; fi; done ;;
              c) cat_stat "$k"; v=1; if [ "$CS" -eq "$CT" ]; then v=0; fi
                 for ((n=0;n<N;n++)); do
                   if [ "${CATS[n]}" = "${CATEGORIES[k]%%|*}" ]; then sel[n]=$v; fi
                 done ;;
              a) sel[k]=$((1-sel[k])) ;;
              u) UNINSTALL_PICKED=$((1-UNINSTALL_PICKED)) ;;
            esac ;;
      a)    v=0; for ((n=0;n<N;n++)); do if [ "${sel[n]}" -eq 0 ]; then v=1; fi; done
            for ((n=0;n<N;n++)); do sel[n]=$v; done ;;
      q)    printf '\e[?25h'; echo "Annulé."; exit 0 ;;
      '')   break ;;
    esac
    draw
  done
  for ((n=0;n<N;n++)); do if [ "${sel[n]}" -eq 1 ]; then APPS+=("${IDS[n]}"); fi; done
  return 0
}

# =============================== Certificat ====================================
install_cert() {
  local src tmp
  tmp="$(mktemp)"
  src="$(find "$SCRIPT_DIR" -maxdepth 1 -iname 'RIDF_CA.crt' -print -quit 2>/dev/null || true)"
  if [ -n "$src" ]; then
    log "certificat trouvé à côté du script : $src"
    msg "   Certificat local : $src"
    cp "$src" "$tmp"
  else
    log "pas de certificat dans $SCRIPT_DIR -> téléchargement"
    if ! command -v curl >/dev/null 2>&1; then aptq update || true; aptq install curl ca-certificates openssl || return 1; fi
    if ! run curl -fsSL -o "$tmp" "https://$CERT_HOST"; then
      msg "   \e[33mHTTPS impossible (le réseau utilise probablement ce certificat) : repli en HTTP.\e[0m"
      run curl -fsSL -o "$tmp" "http://$CERT_HOST" || { rm -f "$tmp"; return 1; }
    fi
  fi
  if ! grep -q "BEGIN CERTIFICATE" "$tmp"; then
    log "format DER détecté -> conversion PEM"
    command -v openssl >/dev/null 2>&1 || aptq install openssl || return 1
    run openssl x509 -inform der -in "$tmp" -out "$tmp.pem" || return 1
    mv "$tmp.pem" "$tmp"
  fi
  if command -v openssl >/dev/null 2>&1; then
    msg "   Empreinte SHA-256 : $(openssl x509 -in "$tmp" -noout -fingerprint -sha256 2>/dev/null | cut -d= -f2)"
  fi
  run $SUDO install -m 644 "$tmp" "$CERT_PEM" || return 1
  run $SUDO update-ca-certificates || return 1
  rm -f "$tmp"
}

# ============================ Installation des apps ============================
install_craft() { # .deb ArtCraft depuis GitHub, avec vérification SHA-256
  local app="$1" rel url file sums name expected actual pkg
  rel="$WORK/$app.json"
  run curl -fsSL -o "$rel" "https://api.github.com/repos/$ORG/$app/releases/latest" || return 1
  url="$(grep -o "https://[^\"]*-linux-$ARCH\.deb" "$rel" | head -n1 || true)"
  if [ -z "$url" ]; then err "$app : aucun .deb linux-$ARCH dans la dernière release"; return 1; fi
  file="$WORK/$(basename "$url")"; name="$(basename "$file")"
  run curl -fsSL -o "$file" "$url" || return 1
  sums="$WORK/$app.SHA256SUMS.txt"
  if run curl -fsSL -o "$sums" "$(dirname "$url")/SHA256SUMS.txt"; then
    expected="$(awk -v f="$name" '{n=$2; sub(/^\*/,"",n); if(n==f) print $1}' "$sums")"
    actual="$(sha256sum "$file" | cut -d' ' -f1)"
    log "sha256 attendu=$expected obtenu=$actual"
    if [ -n "$expected" ] && [ "$expected" != "$actual" ]; then
      err "$app : somme SHA-256 incorrecte, installation annulée"; return 1
    fi
    [ -n "$expected" ] || msg "   \e[33m$app : absent de SHA256SUMS.txt, vérification sautée\e[0m"
  else
    msg "   \e[33m$app : SHA256SUMS.txt indisponible, vérification sautée\e[0m"
  fi
  pkg="$(dpkg-deb -f "$file" Package 2>/dev/null || echo "$app")"
  record_pkgs "$pkg"
  aptq install "$file"
}

inst_brave() {
  local k; k="$(mktemp)"
  run curl -fsSL -o "$k" https://brave-browser-apt-release.s3.brave.com/brave-browser-archive-keyring.gpg || return 1
  run $SUDO install -m 644 "$k" /usr/share/keyrings/brave-browser-archive-keyring.gpg || return 1
  echo "deb [signed-by=/usr/share/keyrings/brave-browser-archive-keyring.gpg] https://brave-browser-apt-release.s3.brave.com/ stable main" > "$k"
  run $SUDO install -m 644 "$k" /etc/apt/sources.list.d/brave-browser-release.list || return 1
  rm -f "$k"
  aptq update || return 1
  record_pkgs brave-browser
  aptq install brave-browser
}

inst_vscode() {
  local k; k="$(mktemp)"
  run bash -c 'curl -fsSL https://packages.microsoft.com/keys/microsoft.asc | gpg --dearmor > "$1"' _ "$k" || return 1
  run $SUDO install -m 644 "$k" /usr/share/keyrings/microsoft.gpg || return 1
  echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/microsoft.gpg] https://packages.microsoft.com/repos/code stable main" > "$k"
  run $SUDO install -m 644 "$k" /etc/apt/sources.list.d/vscode.list || return 1
  rm -f "$k"
  aptq update || return 1
  record_pkgs code
  aptq install code
}

inst_librewolf() {
  record_pkgs extrepo librewolf
  aptq install extrepo || return 1
  run $SUDO extrepo enable librewolf || return 1
  aptq update || return 1
  aptq install librewolf
}

install_one() { # install_one id
  local id="$1" i idx=-1 meth arg
  for ((i=0;i<N;i++)); do [ "${IDS[i]}" = "$id" ] && idx=$i; done
  [ "$idx" -ge 0 ] || { err "Application inconnue : $id (voir --list)"; return 1; }
  meth="${METHS[idx]}"; arg="${PKGARGS[idx]}"
  log "app=$id méthode=$meth"
  case "$meth" in
    apt)    # shellcheck disable=SC2086
            record_pkgs $arg; aptq install $arg ;;
    craft)  install_craft "$id" ;;
    custom) "inst_$id" ;;
    *)      err "Méthode inconnue pour $id : $meth"; return 1 ;;
  esac
}

do_install() {
  case "$(dpkg --print-architecture)" in
    amd64) ARCH="x86_64" ;;
    arm64) ARCH="aarch64" ;;
    *) echo "Architecture non supportée : $(dpkg --print-architecture)" >&2; exit 1 ;;
  esac
  log "architecture: $ARCH"
  WORK="$(mktemp -d)"; chmod 755 "$WORK"
  trap 'rm -rf "$WORK"' EXIT

  STEP_TOTAL=$(( 3 + ${#APPS[@]} )); STEP_DONE=0
  if [ "$INSTALL_CERT" = "1" ]; then
    bar "Certificat RIDF_CA"
    install_cert || FAILED+=("certificat")
  fi
  tick
  bar "Mise à jour de la liste des paquets"
  aptq update || FAILED+=("apt update")
  tick
  bar "Outils nécessaires (curl, gnupg)"
  aptq install curl ca-certificates gnupg || FAILED+=("outils")
  tick
  local app
  for app in "${APPS[@]}"; do
    bar "$app : installation"
    install_one "$app" || FAILED+=("$app")
    tick
  done
  bar_end
}

# ================================ Désinstallation ==============================
do_uninstall() {
  local pkgs=() p f
  if [ -f "$STATE_FILE" ]; then
    while IFS= read -r p; do
      if [ -n "$p" ] && pkg_installed "$p"; then pkgs+=("$p"); fi
    done < "$STATE_FILE"
  fi
  echo "Seront supprimés :"
  echo "  - paquets installés par ce script : ${pkgs[*]:-(aucun)}"
  echo "  - dépôts ajoutés (Brave, VS Code, LibreWolf)"
  echo "  - certificat $CERT_PEM"
  echo "  - fichiers d'état de ce script ($STATE_DIR)"
  echo "Vos documents ne sont pas touchés."
  confirm "Confirmer la désinstallation ?" || { echo "Annulé."; exit 0; }

  STEP_TOTAL=4; STEP_DONE=0
  bar "Suppression des paquets"
  if [ ${#pkgs[@]} -gt 0 ]; then aptq purge "${pkgs[@]}" || FAILED+=("purge"); fi
  tick
  bar "Suppression des dépôts"
  command -v extrepo >/dev/null 2>&1 && { run $SUDO extrepo disable librewolf || true; }
  for f in "${REPO_FILES[@]}"; do
    if [ -e "$f" ]; then run $SUDO rm -f "$f" || FAILED+=("$f"); fi
  done
  aptq update || true
  tick
  bar "Suppression du certificat RIDF_CA"
  if [ -e "$CERT_PEM" ]; then
    run $SUDO rm -f "$CERT_PEM" || FAILED+=("certificat")
    run $SUDO update-ca-certificates --fresh || FAILED+=("update-ca-certificates")
  fi
  tick
  bar "Nettoyage"
  rm -rf "$STATE_DIR"
  tick
  bar_end
}

uninstall_and_exit() {
  do_uninstall
  echo "Désinstallation terminée. Journal : $LOG_FILE"
  [ ${#FAILED[@]} -eq 0 ] || { echo "Échecs : ${FAILED[*]}" >&2; exit 1; }
  exit 0
}

# ================================= Programme ===================================
if [ "$MODE" = "uninstall" ]; then uninstall_and_exit; fi

APPS=()
if [ "$SEL_ALL" = 1 ]; then
  APPS=("${IDS[@]}")
elif [ "$SEL_MIN" = 1 ]; then
  APPS=("${MIN_APPS[@]}")
elif [ ${#ARGS_APPS[@]} -gt 0 ]; then
  APPS=("${ARGS_APPS[@]}")
elif [ -n "$SILENT_APPS" ]; then
  read -r -a APPS <<< "$SILENT_APPS"
else
  [ -t 0 ] || { echo "Pas de terminal interactif : passez des apps en argument ou remplissez SILENT_APPS." >&2; exit 1; }
  menu
  if [ "$UNINSTALL_PICKED" = 1 ]; then uninstall_and_exit; fi
fi
[ ${#APPS[@]} -gt 0 ] || { echo "Rien à installer."; exit 0; }
echo "À installer : ${APPS[*]}"
log "apps: ${APPS[*]}"
[ "${DRY_RUN:-0}" = "1" ] && exit 0

do_install

echo
if [ ${#FAILED[@]} -eq 0 ]; then
  echo "Terminé sans erreur. Les apps apparaissent dans le lanceur ChromeOS (dossier « Apps Linux »)."
else
  echo "Terminé avec des erreurs : ${FAILED[*]}" >&2
fi
echo "Journal : $LOG_FILE"
[ ${#FAILED[@]} -eq 0 ] || exit 1
