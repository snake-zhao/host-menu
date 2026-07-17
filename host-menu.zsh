#!/usr/bin/env zsh

HOST_MENU_FILE="${HOST_MENU_FILE:-$HOME/.config/host-menu/hosts.tsv}"

if [[ ! -r "$HOST_MENU_FILE" ]]; then
  echo "[host-menu] hosts file not found: $HOST_MENU_FILE"
  return 0 2>/dev/null || exit 0
fi

if ! [[ -t 0 && -t 1 ]] && (( $# == 0 )); then
  echo "[host-menu] no interactive TTY detected; menu UI was not opened." >&2
  echo "[host-menu] use --help or --connect USER HOST [PORT]." >&2
  return 0 2>/dev/null || exit 0
fi

typeset -a hm_aliases hm_users hm_hosts hm_ports hm_passwords hm_comments
typeset -a filtered_indexes

count=0
filtered_count=0
cursor=1
search_query=""

cleanup() {
  tput cnorm >/dev/null 2>&1 || true
  stty echo >/dev/null 2>&1 || true
}

enter_menu_ui() {
  stty -echo >/dev/null 2>&1 || true
  tput civis >/dev/null 2>&1 || true
}

leave_menu_ui() {
  tput cnorm >/dev/null 2>&1 || true
  stty echo >/dev/null 2>&1 || true
}

load_hosts() {
  hm_aliases=()
  hm_users=()
  hm_hosts=()
  hm_ports=()
  hm_passwords=()
  hm_comments=()

  local alias user host port password comment
  while IFS=$'\x1f' read -r alias user host port password comment; do
    hm_aliases+=("$alias")
    hm_users+=("$user")
    hm_hosts+=("$host")
    hm_ports+=("$port")
    hm_passwords+=("$password")
    hm_comments+=("$comment")
  done < <(
    awk '
      BEGIN { FS="\t"; OFS="\037" }
      /^[[:space:]]*$/ { next }
      /^[[:space:]]*#/ { next }
      {
        alias=$1
        user=$2
        host=$3
        port=$4

        if (alias=="" || user=="" || host=="") next
        if (port=="") port="22"

        if (NF>=7 && $5=="") {
          password=$6
          comment=$7
        } else if (NF>=6) {
          password=$5
          comment=$6
        } else {
          password=""
          comment=$5
        }

        print alias, user, host, port, password, comment
      }
    ' "$HOST_MENU_FILE"
  )

  count=${#hm_aliases[@]}
}

apply_filter() {
  filtered_indexes=()

  local q="${(L)search_query}"
  local i row

  for (( i=1; i<=count; i++ )); do
    if [[ -z "$q" ]]; then
      filtered_indexes+=("$i")
      continue
    fi

    row="${hm_aliases[i]} ${hm_users[i]} ${hm_hosts[i]} ${hm_comments[i]}"
    row="${(L)row}"
    if [[ "$row" == *"$q"* ]]; then
      filtered_indexes+=("$i")
    fi
  done

  filtered_count=${#filtered_indexes[@]}

  if (( filtered_count == 0 )); then
    cursor=1
  elif (( cursor > filtered_count )); then
    cursor=$filtered_count
  elif (( cursor < 1 )); then
    cursor=1
  fi
}

render() {
  tput clear
  echo "SSH Host Menu (ENTER connect | / search | e edit | q/ESC skip)"
  echo "--------------------------------------------------------------"
  if [[ -z "$search_query" ]]; then
    echo "Filter: <none>   (press / to search)"
  else
    echo "Filter: $search_query   (press / to change, empty to clear)"
  fi
  echo

  if (( count == 0 )); then
    echo "[host-menu] no valid hosts in $HOST_MENU_FILE"
    echo "Press 'e' to edit hosts file or 'q' to skip."
    return
  fi

  if (( filtered_count == 0 )); then
    echo "[host-menu] no hosts match current filter"
    echo "Press '/' to search again or 'e' to edit hosts file."
    return
  fi

  printf "  %-12s %-18s %-5s %s\n" "USER" "IP" "PORT" "REMARK"
  echo "--------------------------------------------------------------"

  local i idx marker line
  for (( i=1; i<=filtered_count; i++ )); do
    idx=${filtered_indexes[i]}

    if (( i == cursor )); then
      marker=">"
      tput rev
    else
      marker=" "
    fi

    line=$(printf "%s %-12s %-18s %-5s %s" "$marker" "${hm_users[idx]}" "${hm_hosts[idx]}" "${hm_ports[idx]}" "${hm_comments[idx]}")
    echo "$line"

    if (( i == cursor )); then
      tput sgr0
    fi
  done
}

shell_single_quote() {
  local value="$1"
  printf "'%s'" "${value//\'/\'\\\'\'}"
}

expect_install_public_key() {
  local user="$1"
  local host="$2"
  local port="$3"
  local password="$4"
  local keyfile="$5"
  local key_content key_quoted remote_cmd

  key_content="$(< "$keyfile")"
  if [[ -z "$key_content" ]]; then
    return 1
  fi

  key_quoted="$(shell_single_quote "$key_content")"
  remote_cmd="umask 077; mkdir -p ~/.ssh; touch ~/.ssh/authorized_keys; grep -qxF $key_quoted ~/.ssh/authorized_keys || printf '%s\n' $key_quoted >> ~/.ssh/authorized_keys; chmod 700 ~/.ssh; chmod 600 ~/.ssh/authorized_keys; grep -qxF $key_quoted ~/.ssh/authorized_keys && printf HOST_MENU_KEY_INSTALLED"

  EXPECT_USER="$user" EXPECT_HOST="$host" EXPECT_PORT="$port" EXPECT_PASSWORD="$password" EXPECT_REMOTE_CMD="$remote_cmd" /usr/bin/expect <<'EOF_EXPECT'
set timeout 30
set user $env(EXPECT_USER)
set host $env(EXPECT_HOST)
set port $env(EXPECT_PORT)
set password $env(EXPECT_PASSWORD)
set remote_cmd $env(EXPECT_REMOTE_CMD)

spawn ssh -x -p $port -o ForwardX11=no -o PreferredAuthentications=password,keyboard-interactive -o PubkeyAuthentication=no -o NumberOfPasswordPrompts=1 $user@$host $remote_cmd
expect {
  -re "(?i)are you sure you want to continue connecting" {
    send -- "yes\r"
    exp_continue
  }
  -re "(?i)password:" {
    send -- "$password\r"
    exp_continue
  }
  -re "HOST_MENU_KEY_INSTALLED" {
    exit 0
  }
  timeout {
    exit 124
  }
  eof {
    catch wait result
    exit [lindex $result 3]
  }
}
EOF_EXPECT
}

expect_password_login() {
  local user="$1"
  local host="$2"
  local port="$3"
  local password="$4"

  EXPECT_USER="$user" EXPECT_HOST="$host" EXPECT_PORT="$port" EXPECT_PASSWORD="$password" /usr/bin/expect <<'EOF_EXPECT'
set timeout -1
set user $env(EXPECT_USER)
set host $env(EXPECT_HOST)
set port $env(EXPECT_PORT)
set password $env(EXPECT_PASSWORD)

spawn ssh -x -p $port -o ForwardX11=no -o PreferredAuthentications=password,keyboard-interactive -o PubkeyAuthentication=no -o NumberOfPasswordPrompts=1 $user@$host
expect {
  -re "(?i)are you sure you want to continue connecting" {
    send -- "yes\r"
    exp_continue
  }
  -re "(?i)password:" {
    send -- "$password\r"
    exp_continue
  }
  timeout {
    exit 124
  }
  eof {
    catch wait result
    exit [lindex $result 3]
  }
}
EOF_EXPECT
}

attempt_connect() {
  local idx="$1"
  local user="${hm_users[idx]}"
  local host="${hm_hosts[idx]}"
  local port="${hm_ports[idx]}"
  local password="${hm_passwords[idx]}"
  local target="${user}@${host}"
  local keyfile="$HOME/.ssh/id_ed25519.pub"
  local rc

  tput clear
  echo "[host-menu] connecting: $target (port $port)"
  echo "[host-menu] auth mode: key first"
  echo

  ssh -x -p "$port" -o ForwardX11=no -o PreferredAuthentications=publickey -o PubkeyAuthentication=yes -o PasswordAuthentication=no -o NumberOfPasswordPrompts=0 "$target"
  rc=$?

  if (( rc == 0 )); then
    return 0
  fi

  echo
  echo "[host-menu] key auth failed (code $rc)"

  if [[ -z "$password" ]]; then
    echo "[host-menu] no password set in hosts.tsv for this host"
    if [[ -f "$keyfile" ]]; then
      echo "[host-menu] add a password in hosts.tsv to install the local public key automatically."
    fi
    return "$rc"
  fi

  if ! command -v expect >/dev/null 2>&1; then
    echo "[host-menu] expect not found, cannot auto password login"
    return "$rc"
  fi

  if [[ -f "$keyfile" ]]; then
    echo "[host-menu] installing local public key with password auth..."
    expect_install_public_key "$user" "$host" "$port" "$password" "$keyfile"
    local copy_rc=$?

    if (( copy_rc == 0 )); then
      echo "[host-menu] public key installed, retrying key auth..."
      ssh -x -p "$port" -o ForwardX11=no "$target"
      rc=$?
      if (( rc == 0 )); then
        return 0
      fi
      echo "[host-menu] key retry failed (code $rc), fallback to password login"
    else
      echo "[host-menu] public key install failed (code $copy_rc), fallback to password login"
    fi
  fi

  echo "[host-menu] trying password login..."
  expect_password_login "$user" "$host" "$port" "$password"
  return $?
}

open_editor() {
  local editor="${EDITOR:-vi}"

  leave_menu_ui
  echo
  echo "[host-menu] opening editor: $editor"

  if [[ "$editor" == *" "* ]]; then
    eval "$editor \"$HOST_MENU_FILE\""
  else
    "$editor" "$HOST_MENU_FILE"
  fi

  load_hosts
  apply_filter
  enter_menu_ui
}

find_host_index() {
  local want_user="$1"
  local want_host="$2"
  local want_port="${3:-22}"
  local i

  for (( i=1; i<=count; i++ )); do
    if [[ "${hm_users[i]}" == "$want_user" && "${hm_hosts[i]}" == "$want_host" && "${hm_ports[i]:-22}" == "$want_port" ]]; then
      echo "$i"
      return 0
    fi
  done

  return 1
}

show_usage() {
  echo "Usage:"
  echo "  host-menu.zsh"
  echo "  host-menu.zsh --connect USER HOST [PORT]"
  echo
  echo "SSH syntax reminder: use USER@HOST, for example:"
  echo "  ssh plutozhao@172.18.23.181"
}

prompt_search() {
  leave_menu_ui
  tput clear
  echo "Search Hosts"
  echo "------------"
  echo "Type keyword and press ENTER. Empty input clears filter."
  echo "Match fields: alias, user, ip, remark"
  echo
  printf "keyword> "
  IFS= read -r search_query < /dev/tty
  apply_filter
  enter_menu_ui
}

load_hosts
apply_filter

if (( $# > 0 )); then
  case "$1" in
    --connect)
      if (( $# < 3 || $# > 4 )); then
        show_usage >&2
        return 2 2>/dev/null || exit 2
      fi

      idx="$(find_host_index "$2" "$3" "${4:-22}")"
      if [[ -z "$idx" ]]; then
        echo "[host-menu] host not found in $HOST_MENU_FILE: $2@$3:${4:-22}" >&2
        echo "[host-menu] use SSH as: ssh $2@$3" >&2
        return 1 2>/dev/null || exit 1
      fi

      attempt_connect "$idx"
      return $? 2>/dev/null || exit $?
      ;;
    -h|--help)
      show_usage
      return 0 2>/dev/null || exit 0
      ;;
    *)
      show_usage >&2
      return 2 2>/dev/null || exit 2
      ;;
  esac
fi

trap cleanup EXIT INT TERM
enter_menu_ui

while true; do
  render

  key=""
  IFS= read -rs -k1 key < /dev/tty

  if [[ "$key" == $'\x1b' ]]; then
    local k2="" k3=""
    IFS= read -rs -k1 -t 0.02 k2
    if [[ "$k2" == "[" ]]; then
      IFS= read -rs -k1 -t 0.02 k3
      case "$k3" in
        A)
          (( cursor > 1 )) && ((cursor--))
          ;;
        B)
          (( cursor < filtered_count )) && ((cursor++))
          ;;
        *)
          break
          ;;
      esac
    else
      break
    fi
    continue
  fi

  case "$key" in
    ""|$'\n'|$'\r')
      if (( filtered_count == 0 )); then
        continue
      fi
      leave_menu_ui
      attempt_connect "${filtered_indexes[cursor]}"
      break
      ;;
    [qQ])
      break
      ;;
    /)
      prompt_search
      ;;
    [eE])
      open_editor
      ;;
  esac
done

cleanup
return 0 2>/dev/null || exit 0
