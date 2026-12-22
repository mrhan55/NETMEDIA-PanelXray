<?php

namespace App\Services;

use InvalidArgumentException;
use RuntimeException;

class SshBannerService
{
    public const MAX_BYTES = 8192;
    public const BANNER_FILE = '/etc/netmedia-panel/banner.txt';

    /** Drop-in OpenSSH milik panel (dimuat lewat Include di baris awal sshd_config). */
    public const SSHD_BANNER_CONF = '/etc/ssh/sshd_config.d/99-netmedia-banner.conf';

    /** Unit yang benar-benar menjalankan dropbear untuk SSH-over-WS. */
    public const DROPBEAR_UNIT = 'netmedia-dropbear';

    public function __construct(
        protected VpnService $vpn
    ) {}

    public function getStatus(): array
    {
        $cmd = <<<'BASH'
BANNER_FILE="/etc/netmedia-panel/banner.txt"
SSHD_CFG="/etc/ssh/sshd_config"
SSHD_DIR="/etc/ssh/sshd_config.d"
DB_UNIT="netmedia-dropbear"

B64=""
MTIME="0"
if [ -f "$BANNER_FILE" ]; then
  B64=$(base64 "$BANNER_FILE" 2>/dev/null | tr -d '\r\n' || true)
  MTIME=$(stat -c '%Y' "$BANNER_FILE" 2>/dev/null || echo "0")
fi

# ---- OpenSSH: pakai konfigurasi efektif, bukan tebakan grep ----
SSHD_OK="0"
if command -v sshd >/dev/null 2>&1; then
  EFF_BANNER=$(sshd -T 2>/dev/null | awk 'tolower($1)=="banner"{print $2; exit}' || true)
  [ "$EFF_BANNER" = "$BANNER_FILE" ] && SSHD_OK="1"
else
  grep -REq "^[[:space:]]*Banner[[:space:]]+${BANNER_FILE}([[:space:]]|$)" "$SSHD_CFG" "$SSHD_DIR" 2>/dev/null && SSHD_OK="1"
fi

# ---- Dropbear: baca ExecStart efektif dari unit netmedia-dropbear ----
db_exec() {
  local line
  line=$(systemctl show -p ExecStart --value "$DB_UNIT" 2>/dev/null | sed -n 's/.*argv\[\]=\([^;]*\).*/\1/p' | head -1)
  if [ -z "$line" ]; then
    line=$(systemctl cat "$DB_UNIT" 2>/dev/null | awk '/^ExecStart=/{sub(/^ExecStart=/,""); v=$0} END{print v}')
  fi
  printf '%s' "$line"
}

DB_EXEC=$(db_exec)
DB_OK="0"
case " $DB_EXEC " in
  *" -b $BANNER_FILE "*) DB_OK="1" ;;
esac

# Apakah proses yang berjalan memang sudah memuat banner (bukan hanya config)?
DB_RUNNING="0"
if pgrep -af dropbear 2>/dev/null | grep -q -- "-b $BANNER_FILE"; then
  DB_RUNNING="1"
fi
DB_STATE=$(systemctl is-active "$DB_UNIT" 2>/dev/null || echo unknown)

printf 'SSHD_OK=%s\nDB_OK=%s\nDB_RUNNING=%s\nDB_STATE=%s\nMTIME=%s\nB64=%s\n' \
  "$SSHD_OK" "$DB_OK" "$DB_RUNNING" "$DB_STATE" "$MTIME" "$B64"
BASH;

        $res = $this->vpn->executeBash($cmd);
        if (empty($res['success'])) {
            throw new RuntimeException(
                'Gagal membaca status banner SSH dari VPS: ' . trim((string) ($res['error'] ?? $res['output'] ?? 'bridge error')),
                503
            );
        }

        $sshdOk = false;
        $dbOk = false;
        $dbRunning = false;
        $dbState = 'unknown';
        $mtime = 0;
        $b64 = '';

        foreach (explode("\n", (string) ($res['output'] ?? '')) as $line) {
            $line = trim($line);
            if (str_starts_with($line, 'SSHD_OK=')) {
                $sshdOk = trim(substr($line, 8)) === '1';
            } elseif (str_starts_with($line, 'DB_OK=')) {
                $dbOk = trim(substr($line, 6)) === '1';
            } elseif (str_starts_with($line, 'DB_RUNNING=')) {
                $dbRunning = trim(substr($line, 11)) === '1';
            } elseif (str_starts_with($line, 'DB_STATE=')) {
                $dbState = trim(substr($line, 9));
            } elseif (str_starts_with($line, 'MTIME=')) {
                $mtime = (int) trim(substr($line, 6));
            } elseif (str_starts_with($line, 'B64=')) {
                $b64 = trim(substr($line, 4));
            }
        }

        $decoded = $b64 !== '' ? base64_decode($b64, true) : '';
        $content = is_string($decoded) ? str_replace(["\r\n", "\r"], "\n", $decoded) : '';
        $enabled = trim($content) !== '' && ($sshdOk || $dbOk);

        return [
            'enabled' => $enabled,
            'content' => $content,
            'bytes' => strlen($content),
            'max_bytes' => self::MAX_BYTES,
            'banner_file' => self::BANNER_FILE,
            'sshd_configured' => $sshdOk,
            'dropbear_configured' => $dbOk,
            'dropbear_running' => $dbRunning,
            'dropbear_service' => $dbState,
            'updated_at' => $mtime > 0 ? gmdate('Y-m-d\TH:i:s\Z', $mtime) : null,
        ];
    }

    public function update(string $content, bool $enabled = true): array
    {
        if (str_contains($content, "\0")) {
            throw new InvalidArgumentException('Banner SSH tidak boleh mengandung karakter NUL.');
        }

        $normalized = str_replace(["\r\n", "\r"], "\n", $content);
        if (strlen($normalized) > self::MAX_BYTES) {
            throw new InvalidArgumentException('Ukuran banner SSH melebihi batas maksimal ' . self::MAX_BYTES . ' byte.');
        }

        $effectiveEnabled = $enabled && trim($normalized) !== '';
        $payload = $effectiveEnabled ? $normalized : '';
        if ($payload !== '' && !str_ends_with($payload, "\n")) {
            $payload .= "\n";
        }

        $mode = $effectiveEnabled ? 'enable' : 'disable';
        $b64 = base64_encode($payload);

        $template = <<<'BASH'
set -u
BANNER_FILE="/etc/netmedia-panel/banner.txt"
SSHD_CFG="/etc/ssh/sshd_config"
SSHD_DIR="/etc/ssh/sshd_config.d"
SSHD_BANNER_CONF="$SSHD_DIR/99-netmedia-banner.conf"
DB_UNIT="netmedia-dropbear"
DB_OVR="/etc/systemd/system/$DB_UNIT.service.d/override.conf"
MODE="__MODE__"
B64="__B64__"

RELOAD_SSHD=0
RESTART_DB=0

# ---- 0. Snapshot state sebelum diubah (untuk zero-disconnect) ----
OLD_SUM=""
[ -f "$BANNER_FILE" ] && OLD_SUM=$(sha256sum "$BANNER_FILE" | awk '{print $1}')
OLD_EFF=$(sshd -T 2>/dev/null | awk 'tolower($1)=="banner"{print $2; exit}' || true)

# ---- 1. Tulis banner ----
TMP_BANNER=$(mktemp /tmp/panelxray-banner.XXXXXX)
if [ -n "$B64" ]; then
  printf '%s' "$B64" | base64 -d > "$TMP_BANNER" 2>/dev/null || { rm -f "$TMP_BANNER"; echo "DECODE_ERR"; exit 1; }
fi
install -m 644 "$TMP_BANNER" "$BANNER_FILE" || { rm -f "$TMP_BANNER"; echo "WRITE_ERR"; exit 1; }
rm -f "$TMP_BANNER"

# ---- 2. OpenSSH ----
SSHD_BAK=$(mktemp /tmp/panelxray-sshd-bak.XXXXXX)
cp -a "$SSHD_CFG" "$SSHD_BAK" 2>/dev/null || true
CONF_BAK=""
if [ -f "$SSHD_BANNER_CONF" ]; then
  CONF_BAK=$(mktemp /tmp/panelxray-conf-bak.XXXXXX)
  cp -a "$SSHD_BANNER_CONF" "$CONF_BAK" 2>/dev/null || true
fi

# Hapus baris Banner lama yang menunjuk ke banner file (main config + conf.d lain)
sed -i "\#^[[:space:]]*Banner[[:space:]]\+${BANNER_FILE}#d" "$SSHD_CFG" 2>/dev/null || true
if [ -d "$SSHD_DIR" ]; then
  for f in "$SSHD_DIR"/*.conf; do
    [ -e "$f" ] || continue
    [ "$f" = "$SSHD_BANNER_CONF" ] && continue
    sed -i "\#^[[:space:]]*Banner[[:space:]]\+${BANNER_FILE}#d" "$f" 2>/dev/null || true
  done
fi

if [ "$MODE" = "enable" ]; then
  if [ -d "$SSHD_DIR" ]; then
    printf 'Banner %s\n' "$BANNER_FILE" > "$SSHD_BANNER_CONF"
  else
    printf 'Banner %s\n' "$BANNER_FILE" >> "$SSHD_CFG"
  fi
else
  rm -f "$SSHD_BANNER_CONF" 2>/dev/null || true
fi

if command -v sshd >/dev/null 2>&1; then
  if sshd -t >/dev/null 2>&1; then
    EFF=$(sshd -T 2>/dev/null | awk 'tolower($1)=="banner"{print $2; exit}')
    WANT="none"
    [ "$MODE" = "enable" ] && WANT="$BANNER_FILE"
    if [ "$EFF" != "$WANT" ]; then
      echo "SSHD_NOT_EFFECTIVE=$EFF"
    elif [ "$EFF" != "$OLD_EFF" ]; then
      # Hanya perlu reload bila konfigurasi efektif benar-benar berubah
      RELOAD_SSHD=1
    fi
  else
    cp -a "$SSHD_BAK" "$SSHD_CFG" 2>/dev/null || true
    if [ -n "$CONF_BAK" ]; then cp -a "$CONF_BAK" "$SSHD_BANNER_CONF" 2>/dev/null || true; else rm -f "$SSHD_BANNER_CONF" 2>/dev/null || true; fi
    rm -f "$SSHD_BAK" "$CONF_BAK"
    echo "SSHD_TEST_FAILED"
    exit 1
  fi
fi
rm -f "$SSHD_BAK" "$CONF_BAK"

# ---- 3. Dropbear (netmedia-dropbear) ----
db_exec() {
  local line
  line=$(systemctl show -p ExecStart --value "$DB_UNIT" 2>/dev/null | sed -n 's/.*argv\[\]=\([^;]*\).*/\1/p' | head -1)
  if [ -z "$line" ]; then
    line=$(systemctl cat "$DB_UNIT" 2>/dev/null | awk '/^ExecStart=/{sub(/^ExecStart=/,""); v=$0} END{print v}')
  fi
  printf '%s' "$line"
}

CUR_EXEC=$(db_exec)
if [ -n "$CUR_EXEC" ]; then
  NEW_EXEC=$(printf '%s' "$CUR_EXEC" | sed -E 's#(^|[[:space:]])-b[[:space:]]+[^[:space:]]+#\1#g' | sed -E 's/[[:space:]]+/ /g; s/^ //; s/ $//')
  if [ "$MODE" = "enable" ]; then
    NEW_EXEC="$NEW_EXEC -b $BANNER_FILE"
  fi
  if [ "$NEW_EXEC" != "$CUR_EXEC" ]; then
    mkdir -p "$(dirname "$DB_OVR")"
    KEEP=""
    [ -f "$DB_OVR" ] && KEEP=$(grep -vE '^[[:space:]]*ExecStart=' "$DB_OVR" || true)
    {
      printf '%s\n' "$KEEP" | sed '/^[[:space:]]*$/d'
      case "$KEEP" in
        *"[Service]"*) : ;;
        *) printf '[Service]\n' ;;
      esac
      printf 'ExecStart=\nExecStart=%s\n' "$NEW_EXEC"
    } > "$DB_OVR"
    RESTART_DB=1
  fi
else
  echo "DROPBEAR_EXEC_UNKNOWN"
fi

# ---- 4. Terapkan (restart hanya bila ExecStart berubah atau proses belum memuat banner) ----
NEW_SUM=""
[ -f "$BANNER_FILE" ] && NEW_SUM=$(sha256sum "$BANNER_FILE" | awk '{print $1}')
if [ "$RESTART_DB" = "1" ]; then
  systemctl daemon-reload >/dev/null 2>&1 || true
fi
if [ "$MODE" = "enable" ]; then
  DB_HAS_BANNER="0"
  pgrep -af dropbear 2>/dev/null | grep -q -- "-b $BANNER_FILE" && DB_HAS_BANNER="1"
  if [ "$RESTART_DB" = "1" ] || [ "$DB_HAS_BANNER" != "1" ] || [ "$NEW_SUM" != "$OLD_SUM" ]; then
    systemctl restart "$DB_UNIT" >/dev/null 2>&1 || true
    RESTART_DB=1
  fi
else
  if [ "$RESTART_DB" = "1" ]; then
    systemctl restart "$DB_UNIT" >/dev/null 2>&1 || true
  fi
fi
# Beri jeda singkat agar port Dropbear siap kembali sebelum status dibaca
sleep 1
DB_STATE=$(systemctl is-active "$DB_UNIT" 2>/dev/null || echo unknown)
if [ "$DB_STATE" != "active" ]; then
  systemctl start "$DB_UNIT" >/dev/null 2>&1 || true
  sleep 1
  DB_STATE=$(systemctl is-active "$DB_UNIT" 2>/dev/null || echo unknown)
fi
if [ "$RELOAD_SSHD" = "1" ]; then
  systemctl reload ssh >/dev/null 2>&1 || systemctl reload sshd >/dev/null 2>&1 || true
fi

DB_STATE=$(systemctl is-active "$DB_UNIT" 2>/dev/null || echo unknown)
printf 'RELOAD_SSHD=%s\nRESTART_DB=%s\nDB_STATE=%s\nAPPLY_OK=1\n' "$RELOAD_SSHD" "$RESTART_DB" "$DB_STATE"
BASH;

        $cmd = str_replace(['__MODE__', '__B64__'], [$mode, $b64], $template);

        $res = $this->vpn->executeBash($cmd);
        $out = (string) ($res['output'] ?? '');

        if (empty($res['success']) || !str_contains($out, 'APPLY_OK=1')) {
            if (str_contains($out, 'SSHD_TEST_FAILED')) {
                throw new RuntimeException('Validasi sshd -t gagal saat menyinkronkan banner SSH; konfigurasi dikembalikan ke backup.', 500);
            }
            if (str_contains($out, 'DROPBEAR_EXEC_UNKNOWN')) {
                throw new RuntimeException('ExecStart netmedia-dropbear tidak ditemukan di VPS; banner Dropbear tidak dapat disinkronkan.', 503);
            }
            throw new RuntimeException(
                'Gagal menyimpan banner SSH ke VPS: ' . trim((string) ($res['error'] ?? $out ?: 'bridge error')),
                503
            );
        }

        $reloadedSshd = str_contains($out, 'RELOAD_SSHD=1');
        $restartedDropbear = str_contains($out, 'RESTART_DB=1');

        $status = $this->getStatus();
        $status['reloaded_sshd'] = $reloadedSshd;
        $status['restarted_dropbear'] = $restartedDropbear;
        $status['zero_disconnect'] = !$reloadedSshd && !$restartedDropbear;

        return $status;
    }
}
