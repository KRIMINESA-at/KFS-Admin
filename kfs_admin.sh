bash
#!/bin/bash

# ==============================================================================
# KRIMINESA-OS v0.1 | KFS GLOBAL ADMIN CONSOLE (LUKS2 HARDENED EDITION)
# Features: Full LUKS2 Block-Level Container Encryption, Auto USB Detection,
#           Consistent USB Image Cloning, Linux ACLs/Groups, & OpenSSL Vault
# ==============================================================================

# 1. Require root/sudo privileges
if [ "$EUID" -ne 0 ]; then
  echo "Error: Root privileges required."
  echo "Usage: sudo kfs-admin"
  exit 1
fi

# Check dependencies
for cmd in cryptsetup openssl sha256sum mkfs.ext4; do
  if ! command -v "$cmd" &> /dev/null; then
    echo "Error: '$cmd' is required. Install missing packages first."
    exit 1
  fi
done

# 2. Global Command Installer (--install)
if [ "${1:-}" == "--install" ]; then
  TARGET_BIN="/usr/local/bin/kfs-admin"
  cp "$0" "$TARGET_BIN"
  chown root:root "$TARGET_BIN"
  chmod 700 "$TARGET_BIN"
  echo "[OK] Installed securely to $TARGET_BIN (mode 700, root only)"
  echo "Launch from anywhere using:"
  echo "  sudo kfs-admin"
  exit 0
fi

# System & Storage Configuration
KFS_MOUNT="/mnt/kfs_core"
MAPPER_NAME="kriminesa_luks_vol"
MAPPER_DEV="/dev/mapper/$MAPPER_NAME"
IMG_NAME="kriminesa_kfs.img"
LOCAL_IMG_DIR="/var/lib/kriminesa"
VAULT_DIR="$KFS_MOUNT/admin_vault"
LOG_FILE="$KFS_MOUNT/core_logs/kfs_audit.log"
TOKEN_DB="$VAULT_DIR/tokens.db"
KFS_GROUP="kfs_operators"
ACTIVE_IMG=""
CLEANED_UP=0

# Pre-computed SHA-256 hash ONLY (no plaintext secret stored)
# Generate your new hash via: printf '%s' 'YOUR_NEW_TOKEN' | sha256sum
MASTER_HASH="REPLACE_WITH_YOUR_NEW_64_CHAR_SHA256_HASH"

if [ "$MASTER_HASH" == "REPLACE_WITH_YOUR_NEW_64_CHAR_SHA256_HASH" ]; then
  echo "Error: MASTER_HASH is not set yet. Generate a SHA-256 hash first."
  exit 1
fi

# Parse optional --token argument or prompt securely without echo
INPUT_TOKEN=""
for arg in "$@"; do
  case $arg in
    --token=*)
      INPUT_TOKEN="${arg#*=}"
      shift
      ;;
  esac
done

if [ -z "$INPUT_TOKEN" ]; then
  read -r -s -p "Enter KFS Master Token: " INPUT_TOKEN
  echo ""
fi

if [ -z "$INPUT_TOKEN" ]; then
  echo "Error: Missing authentication token."
  exit 1
fi

INPUT_HASH=$(printf '%s' "$INPUT_TOKEN" | sha256sum | awk '{print $1}')
unset INPUT_TOKEN

if [ "$INPUT_HASH" != "$MASTER_HASH" ]; then
  echo "ACCESS DENIED: Invalid authentication token."
  exit 1
fi

# Log administrative actions
log_event() {
  if mountpoint -q "$KFS_MOUNT" && [ -f "$LOG_FILE" ]; then
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] [UID:${SUDO_UID:-0}] $1" >> "$LOG_FILE"
  fi
}

# Safe Unmount & LUKS Close Routine on Exit
cleanup_and_exit() {
  if [ "$CLEANED_UP" -eq 1 ]; then
    return 0
  fi
  CLEANED_UP=1

  log_event "ADMIN LOGOUT: Unmounting and locking LUKS2 container."
  echo ""
  echo "[LUKS2] Syncing encrypted blocks to disk..."
  sync
  if mountpoint -q "$KFS_MOUNT"; then
    umount "$KFS_MOUNT"
    echo "[LUKS2] Unmounted $KFS_MOUNT."
  fi
  if [ -e "$MAPPER_DEV" ]; then
    cryptsetup luksClose "$MAPPER_NAME"
    echo "[LUKS2] Closed encrypted mapper ($MAPPER_NAME)."
  fi
  echo "Kriminesa-OS KFS Core locked and encrypted. Goodbye."
  exit 0
}

trap cleanup_and_exit EXIT SIGINT SIGTERM SIGHUP

# Automatic USB / Loopback LUKS2 Image Discovery & Mounting
mount_kfs_storage() {
  mkdir -p "$KFS_MOUNT" "$LOCAL_IMG_DIR"
  chmod 700 "$LOCAL_IMG_DIR"

  if mountpoint -q "$KFS_MOUNT"; then
    echo "[STORAGE] $KFS_MOUNT is already mounted."
    return 0
  fi

  USB_IMG=$(find /media /run/media -maxdepth 3 -name "$IMG_NAME" 2>/dev/null | head -n 1)

  if [ -n "$USB_IMG" ]; then
    ACTIVE_IMG="$USB_IMG"
    echo "[LUKS2] External USB KFS encrypted container detected: $ACTIVE_IMG"
  else
    ACTIVE_IMG="$LOCAL_IMG_DIR/$IMG_NAME"
    if [ ! -f "$ACTIVE_IMG" ]; then
      echo "[LUKS2] No container found. Provisioning new 512MB LUKS2 encrypted image..."
      dd if=/dev/zero of="$ACTIVE_IMG" bs=1M count=512 status=none
      chmod 600 "$ACTIVE_IMG"

      echo "[LUKS2] Set the master encryption passphrase for your new KFS volume:"
      if ! cryptsetup luksFormat --type luks2 -q "$ACTIVE_IMG"; then
        rm -f "$ACTIVE_IMG"
        echo "[CRITICAL] LUKS2 formatting aborted."
        exit 1
      fi

      echo "[LUKS2] Unlocking new volume to format internal ext4 filesystem..."
      cryptsetup luksOpen "$ACTIVE_IMG" "$MAPPER_NAME"
      mkfs.ext4 -F -L "KFS_SECURE" "$MAPPER_DEV" > /dev/null 2>&1
      mount "$MAPPER_DEV" "$KFS_MOUNT"
      echo "[LUKS2] Encrypted container initialized and mounted [OK]"
      return 0
    else
      echo "[LUKS2] Loading local encrypted container: $ACTIVE_IMG"
    fi
  fi

  echo "[LUKS2] Enter LUKS passphrase to unlock $ACTIVE_IMG:"
  if ! cryptsetup luksOpen "$ACTIVE_IMG" "$MAPPER_NAME"; then
    echo "[CRITICAL] Failed to unlock LUKS2 container. Wrong passphrase or corrupted header."
    exit 1
  fi

  if ! mount "$MAPPER_DEV" "$KFS_MOUNT"; then
    cryptsetup luksClose "$MAPPER_NAME"
    echo "[CRITICAL] Failed to mount decrypted mapper device."
    exit 1
  fi
  echo "[LUKS2] Decrypted & mounted $ACTIVE_IMG -> $KFS_MOUNT [OK]"
}

# Initialize KFS folders and Linux system group inside the decrypted volume
init_kfs() {
  if ! getent group "$KFS_GROUP" > /dev/null; then
    groupadd "$KFS_GROUP"
  fi

  mkdir -p "$VAULT_DIR" "$KFS_MOUNT/core_logs" "$KFS_MOUNT/shared_nodes"
  chown -R root:root "$KFS_MOUNT"
  chmod 700 "$VAULT_DIR"
  chown root:"$KFS_GROUP" "$KFS_MOUNT/shared_nodes"
  chmod 770 "$KFS_MOUNT/shared_nodes"

  touch "$LOG_FILE" "$TOKEN_DB"
  chmod 600 "$TOKEN_DB" "$LOG_FILE"

  if [ ! -s "$TOKEN_DB" ]; then
    echo "MASTER_KEY_01 | Root_Full_KFS | $(date +%F) | ACTIVE" >> "$TOKEN_DB"
  fi
}

# Boot Sequence
mount_kfs_storage
init_kfs
log_event "ADMIN LOGIN: Session authenticated. Encrypted Source: ${ACTIVE_IMG:-Active Mapper}"

clear
echo "=========================================================="
echo "  KRIMINESA-OS v0.1 | KFS GLOBAL ADMIN CONSOLE (LUKS2)"
echo "  Kernel:  $(uname -srm)"
echo "  Mount:   $KFS_MOUNT (Mapper: $MAPPER_NAME)"
echo "  Source:  ${ACTIVE_IMG:-Pre-mounted}"
echo "=========================================================="

# Main Admin Loop
while true; do
  echo ""
  echo "--- AVAILABLE ADMIN MODULES ---"
  echo "1) Real-Time System & LUKS2 Container Telemetry"
  echo "2) Manage Real Linux Users & KFS Group ($KFS_GROUP)"
  echo "3) Double-Encrypted Admin Vault (OpenSSL AES-256 inside LUKS2)"
  echo "4) Export / Clone KFS Container to Connected USB Drive"
  echo "5) Security & Token Database"
  echo "6) View Live Audit Logs"
  echo "7) Lock LUKS2 Volume & Exit"
  read -r -p "kfs-admin@kriminesa-v0.1> " choice

  case $choice in
    1)
      echo ""
      echo "--- REAL SYSTEM & LUKS2 TELEMETRY ---"
      echo "Hostname:    $(hostname)"
      echo "Uptime:      $(uptime -p)"
      echo "CPU Load:    $(uptime | awk -F'load average:' '{ print $2 }')"
      echo "Memory:      $(free -h | awk '/^Mem:/ {print $3 " / " $2}')"
      echo "Container:   ${ACTIVE_IMG:-Active}"
      echo "KFS Space:   $(df -h "$KFS_MOUNT" | awk 'NR==2 {print $3 " / " $2 " (" $5 ")"}')"
      echo ""
      cryptsetup status "$MAPPER_NAME"
      log_event "Checked system and LUKS2 telemetry."
      ;;

    2)
      while true; do
        echo ""
        echo "--- LINUX USER & GROUP MANAGER ($KFS_GROUP) ---"
        echo "Current Group Members: $(getent group "$KFS_GROUP" | cut -d: -f4)"
        echo ""
        echo "[A] Create New Linux User & Add to $KFS_GROUP"
        echo "[G] Add Existing Linux User to $KFS_GROUP"
        echo "[L] Lock/Disable a Linux User Account"
        echo "[U] Unlock a Linux User Account"
        echo "[B] Back to Main Console"
        read -r -p "kfs-admin@kriminesa-v0.1:users> " u_choice

        case $u_choice in
          [Aa])
            read -r -p "Enter new Linux username: " new_user
            if id "$new_user" &>/dev/null; then
              echo "[ERROR] User '$new_user' already exists."
            else
              useradd -m -s /bin/bash -G "$KFS_GROUP" "$new_user"
              echo "Set password for $new_user:"
              passwd "$new_user"
              echo "[OK] User '$new_user' created and added to $KFS_GROUP."
              log_event "Created Linux user '$new_user' in group $KFS_GROUP."
            fi
            ;;
          [Gg])
            read -r -p "Enter existing username: " mod_user
            if id "$mod_user" &>/dev/null; then
              usermod -aG "$KFS_GROUP" "$mod_user"
              echo "[OK] Added '$mod_user' to $KFS_GROUP."
              log_event "Added existing user '$mod_user' to $KFS_GROUP."
            else
              echo "[ERROR] User '$mod_user' does not exist."
            fi
            ;;
          [Ll])
            read -r -p "Enter username to lock: " lock_user
            if id "$lock_user" &>/dev/null; then
              usermod -L "$lock_user"
              echo "[OK] Locked user account '$lock_user'."
              log_event "Locked user account '$lock_user'."
            else
              echo "[ERROR] User '$lock_user' does not exist."
            fi
            ;;
          [Uu])
            read -r -p "Enter username to unlock: " unlock_user
            if id "$unlock_user" &>/dev/null; then
              usermod -U "$unlock_user"
              echo "[OK] Unlocked user account '$unlock_user'."
              log_event "Unlocked user account '$unlock_user'."
            else
              echo "[ERROR] User '$unlock_user' does not exist."
            fi
            ;;
          [Bb])
            break
            ;;
          *)
            echo "[ERROR] Invalid selection."
            ;;
        esac
      done
      ;;

    3)
      echo ""
      echo "--- DOUBLE-ENCRYPTED ADMIN VAULT (AES-256-CBC) ---"
      echo "Vault Path: $VAULT_DIR"
      ls -lh "$VAULT_DIR"
      echo ""
      echo "[E] Encrypt a file into Vault"
      echo "[D] Decrypt a file from Vault"
      echo "[B] Back"
      read -r -p "kfs-admin@kriminesa-v0.1:vault> " v_choice

      case $v_choice in
        [Ee])
          read -r -p "Enter full path of source file to encrypt: " src_file
          if [ -f "$src_file" ]; then
            base_name=$(basename "$src_file")
            openssl enc -aes-256-cbc -pbkdf2 -salt -in "$src_file" -out "$VAULT_DIR/${base_name}.enc"
            chmod 600 "$VAULT_DIR/${base_name}.enc"
            echo "[OK] Encrypted to $VAULT_DIR/${base_name}.enc"
            log_event "Encrypted file '$base_name' into OpenSSL vault."
          else
            echo "[ERROR] Source file not found."
          fi
          ;;
        [Dd])
          read -r -p "Enter encrypted filename inside Vault (e.g. secret.txt.enc): " enc_name
          if [ -f "$VAULT_DIR/$enc_name" ]; then
            read -r -p "Enter destination output path: " out_file
            openssl enc -d -aes-256-cbc -pbkdf2 -in "$VAULT_DIR/$enc_name" -out "$out_file"
            echo "[OK] Decrypted to $out_file"
            log_event "Decrypted vault file '$enc_name'."
          else
            echo "[ERROR] File not found in Vault."
          fi
          ;;
      esac
      ;;

    4)
      echo ""
      echo "--- CONSISTENT USB IMAGE CLONING ---"
      USB_TARGET=$(find /media /run/media -mindepth 1 -maxdepth 2 -type d 2>/dev/null | head -n 1)
      if [ -z "$USB_TARGET" ]; then
        echo "[ERROR] No mounted USB drive detected under /media or /run/media."
      else
        echo "Detected USB target: $USB_TARGET"
        read -r -p "Temporarily lock & clone $ACTIVE_IMG to $USB_TARGET/$IMG_NAME? [y/N]: " confirm_clone
        if [[ "$confirm_clone" =~ ^[Yy]$ ]]; then
          log_event "Starting consistent USB clone to $USB_TARGET/$IMG_NAME"
          sync
          umount "$KFS_MOUNT"
          cryptsetup luksClose "$MAPPER_NAME"
          cp "$ACTIVE_IMG" "$USB_TARGET/$IMG_NAME"
          sync
          echo "[OK] Consistent LUKS2 clone written to $USB_TARGET/$IMG_NAME"
          echo "[LUKS2] Re-opening local KFS volume..."
          cryptsetup luksOpen "$ACTIVE_IMG" "$MAPPER_NAME"
          mount "$MAPPER_DEV" "$KFS_MOUNT"
          log_event "Completed consistent USB clone and remounted KFS."
        fi
      fi
      ;;

    5)
      echo ""
      echo "--- SECURITY & TOKEN DATABASE ---"
      cat "$TOKEN_DB"
      echo ""
      echo "[G] Generate new random Master Token & SHA-256 Hash"
      echo "[B] Back"
      read -r -p "kfs-admin@kriminesa-v0.1:security> " s_choice
      if [[ "$s_choice" =~ ^[Gg]$ ]]; then
        NEW_TOK=$(openssl rand -base64 24)
        NEW_HASH=$(printf '%s' "$NEW_TOK" | sha256sum | awk '{print $1}')
        echo ""
        echo "New Master Token (save in password manager): $NEW_TOK"
        echo "New MASTER_HASH (paste into script):         $NEW_HASH"
        unset NEW_TOK
        log_event "Generated new master token hash candidate."
      fi
      ;;

    6)
      echo ""
      echo "--- LIVE AUDIT LOGS (LAST 30 ENTRIES) ---"
      tail -n 30 "$LOG_FILE"
      ;;

    7)
      cleanup_and_exit
      ;;

    *)
      echo "[ERROR] Invalid selection."
      ;;
  esac
done