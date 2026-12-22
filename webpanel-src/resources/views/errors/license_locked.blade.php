<!DOCTYPE html>
<html lang="id">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <meta name="csrf-token" content="{{ csrf_token() }}">
    <title>Verifikasi Lisensi - VPN NETMEDIA Panel</title>
    <link rel="preconnect" href="https://fonts.googleapis.com">
    <link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
    <link href="https://fonts.googleapis.com/css2?family=Outfit:wght@400;500;600;700&display=swap" rel="stylesheet">
    <link href="https://cdnjs.cloudflare.com/ajax/libs/font-awesome/6.4.0/css/all.min.css" rel="stylesheet">
    <style>
        :root {
            --primary-color: #be123c;
            --primary-light: #1976d2;
            --danger-bg: #fef2f2;
            --danger-border: #fecaca;
            --danger-text: #dc2626;
            --success-bg: #ecfdf5;
            --success-border: #a7f3d0;
            --success-text: #059669;
            --info-bg: #eff6ff;
            --info-border: #bfdbfe;
            --info-text: #1d4ed8;
            --text-dark: #1e293b;
            --text-muted: #64748b;
            --bg-color: #f1f5f9;
            --white: #ffffff;
            --border: #e2e8f0;
            --radius-lg: 18px;
            --radius-md: 12px;
            --shadow-xl: 0 20px 30px -8px rgba(15, 23, 42, 0.12), 0 8px 12px -6px rgba(15, 23, 42, 0.05);
            --transition: all 0.25s cubic-bezier(0.4, 0, 0.2, 1);
        }

        * { box-sizing: border-box; }

        body {
            margin: 0;
            font-family: 'Outfit', system-ui, -apple-system, sans-serif;
            background-color: var(--bg-color);
            background-image:
                radial-gradient(at 0% 0%, rgba(59, 130, 246, 0.28) 0, transparent 52%),
                radial-gradient(at 100% 100%, rgba(13, 71, 161, 0.24) 0, transparent 52%);
            color: var(--text-dark);
            min-height: 100vh;
            display: flex;
            align-items: center;
            justify-content: center;
            padding: 1.5rem;
        }

        .lock-card {
            width: 100%;
            max-width: 560px;
            background: var(--white);
            border-radius: var(--radius-lg);
            box-shadow: var(--shadow-xl);
            border: 1px solid rgba(226, 232, 240, 0.9);
            overflow: hidden;
        }

        .lock-header {
            background: linear-gradient(135deg, var(--primary-color), var(--primary-light));
            color: var(--white);
            padding: 1.75rem 2rem;
            display: flex;
            align-items: center;
            justify-content: space-between;
            gap: 1rem;
            flex-wrap: wrap;
        }

        .brand-row {
            display: flex;
            align-items: center;
            gap: 0.85rem;
        }

        .brand-icon {
            width: 44px;
            height: 44px;
            border-radius: 12px;
            background: rgba(255, 255, 255, 0.18);
            display: flex;
            align-items: center;
            justify-content: center;
            font-size: 1.25rem;
            flex-shrink: 0;
        }

        .brand-name {
            font-size: 1.25rem;
            font-weight: 700;
            margin: 0;
            line-height: 1.2;
        }

        .brand-sub {
            font-size: 0.84rem;
            opacity: 0.85;
            margin: 2px 0 0 0;
        }

        .status-pill {
            display: inline-flex;
            align-items: center;
            gap: 6px;
            background: rgba(220, 38, 38, 0.92);
            color: #fff;
            font-size: 0.72rem;
            font-weight: 700;
            letter-spacing: 0.04em;
            padding: 6px 12px;
            border-radius: 999px;
            border: 1px solid rgba(255, 255, 255, 0.22);
            white-space: nowrap;
        }

        .lock-body {
            padding: 1.85rem 2rem 2rem;
        }

        .lock-title {
            font-size: 1.35rem;
            font-weight: 700;
            margin: 0 0 0.5rem 0;
            color: var(--text-dark);
        }

        .lock-message {
            font-size: 0.95rem;
            line-height: 1.6;
            color: var(--text-muted);
            margin: 0 0 1.25rem 0;
        }

        .meta-grid {
            display: grid;
            grid-template-columns: repeat(2, minmax(0, 1fr));
            gap: 0.75rem;
            margin-bottom: 1.25rem;
        }

        .meta-box {
            background: #f8fafc;
            border: 1px solid var(--border);
            border-radius: var(--radius-md);
            padding: 0.75rem 0.95rem;
        }

        .meta-label {
            font-size: 0.74rem;
            color: var(--text-muted);
            margin-bottom: 3px;
        }

        .meta-val {
            font-size: 0.88rem;
            font-weight: 600;
            color: var(--text-dark);
            word-break: break-word;
        }

        .notice-info {
            display: flex;
            align-items: flex-start;
            gap: 0.75rem;
            background: var(--info-bg);
            border: 1px solid var(--info-border);
            color: var(--info-text);
            border-radius: var(--radius-md);
            padding: 0.85rem 1rem;
            font-size: 0.86rem;
            line-height: 1.5;
            margin-bottom: 1.25rem;
        }

        .feedback-box {
            display: none;
            align-items: flex-start;
            gap: 0.65rem;
            border-radius: var(--radius-md);
            padding: 0.85rem 1rem;
            font-size: 0.86rem;
            line-height: 1.5;
            margin-bottom: 1rem;
        }

        .feedback-box.is-error {
            display: flex;
            background: var(--danger-bg);
            border: 1px solid var(--danger-border);
            color: var(--danger-text);
        }

        .feedback-box.is-success {
            display: flex;
            background: var(--success-bg);
            border: 1px solid var(--success-border);
            color: var(--success-text);
        }

        .actions-row {
            display: flex;
            gap: 0.75rem;
            flex-wrap: wrap;
            margin-bottom: 1.35rem;
        }

        .btn-refresh {
            flex: 1 1 220px;
            padding: 0.9rem 1.25rem;
            background: linear-gradient(135deg, var(--primary-color), var(--primary-light));
            color: var(--white);
            border: none;
            border-radius: var(--radius-md);
            font-family: 'Outfit', sans-serif;
            font-size: 0.95rem;
            font-weight: 600;
            cursor: pointer;
            display: inline-flex;
            align-items: center;
            justify-content: center;
            gap: 0.55rem;
            transition: var(--transition);
        }

        .btn-refresh:hover:not(:disabled) {
            transform: translateY(-1px);
            box-shadow: 0 10px 18px -4px rgba(13, 71, 161, 0.35);
        }

        .btn-refresh:disabled {
            opacity: 0.75;
            cursor: wait;
        }

        .ssh-panel {
            background: #f8fafc;
            border: 1px solid var(--border);
            border-radius: var(--radius-md);
            padding: 0.95rem 1rem;
        }

        .ssh-head {
            display: flex;
            align-items: center;
            justify-content: space-between;
            gap: 0.5rem;
            margin-bottom: 0.6rem;
        }

        .ssh-title {
            font-size: 0.8rem;
            font-weight: 600;
            color: var(--text-dark);
        }

        .btn-copy {
            background: var(--white);
            border: 1px solid var(--border);
            color: var(--primary-color);
            border-radius: 8px;
            padding: 4px 10px;
            font-size: 0.76rem;
            font-weight: 600;
            font-family: 'Outfit', sans-serif;
            cursor: pointer;
            display: inline-flex;
            align-items: center;
            gap: 5px;
            transition: var(--transition);
        }

        .btn-copy:hover {
            background: var(--info-bg);
            border-color: var(--info-border);
        }

        pre.ssh-cmd {
            margin: 0;
            background: #0f172a;
            color: #38bdf8;
            border-radius: 10px;
            padding: 0.8rem 0.95rem;
            font-size: 0.82rem;
            font-family: ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, monospace;
            overflow-x: auto;
            line-height: 1.55;
        }

        @media (max-width: 560px) {
            body { padding: 1rem; }
            .lock-header, .lock-body { padding: 1.35rem; }
            .meta-grid { grid-template-columns: 1fr; }
        }
    </style>
</head>
<body>
    <div class="lock-card">
        <div class="lock-header">
            <div class="brand-row">
                <div class="brand-icon">
                    <i class="fas fa-shield-halved"></i>
                </div>
                <div>
                    <div class="brand-name">VPN NETMEDIA Panel</div>
                    <div class="brand-sub">{{ $host ?: 'Panel Manajemen VPS' }}</div>
                </div>
            </div>
            <span class="status-pill" id="lockStatusBadge">
                <i class="fas fa-lock"></i>
                <span>SOFT-LOCK &bull; {{ $status }}</span>
            </span>
        </div>

        <div class="lock-body">
            <h1 class="lock-title">Akses Panel Manajemen Ditangguhkan</h1>
            <p class="lock-message" id="lockMessageText">{{ $message }}</p>

            <div class="meta-grid">
                <div class="meta-box">
                    <div class="meta-label">Status Verifikasi</div>
                    <div class="meta-val" id="lockStatusVal">{{ $status }}</div>
                </div>
                <div class="meta-box">
                    <div class="meta-label">Server / Hostname</div>
                    <div class="meta-val">{{ $host ?: '-' }}</div>
                </div>
                @if(!empty($licenseLabel))
                <div class="meta-box">
                    <div class="meta-label">Lisensi Terdaftar</div>
                    <div class="meta-val">{{ $licenseLabel }}</div>
                </div>
                @endif
                @if(!empty($licenseExpiry))
                <div class="meta-box">
                    <div class="meta-label">Masa Aktif</div>
                    <div class="meta-val">{{ strtoupper($licenseExpiry) === 'LIFETIME' ? 'Lifetime' : substr($licenseExpiry, 0, 10) }}</div>
                </div>
                @endif
            </div>

            <div class="notice-info">
                <i class="fas fa-circle-info" style="margin-top: 2px;"></i>
                <div>Akses panel manajemen, REST API, dan layanan VPN ditangguhkan sementara sampai lisensi kembali aktif. Setelah lisensi diaktifkan ulang di server lisensi, klik tombol di bawah untuk menyinkronkan dan memulihkan seluruh layanan secara otomatis.</div>
            </div>

            <div id="refreshFeedback" class="feedback-box {{ session('license_refresh_error') ? 'is-error' : '' }}">
                <i class="fas fa-circle-exclamation" style="margin-top: 2px;"></i>
                <span id="refreshFeedbackText">{{ session('license_refresh_error') }}</span>
            </div>

            <form method="POST" action="{{ $refreshUrl }}" id="licenseRefreshForm" class="actions-row">
                @csrf
                <button type="submit" class="btn-refresh" id="btnRefreshLicense">
                    <i class="fas fa-arrows-rotate" id="btnRefreshIcon"></i>
                    <span id="btnRefreshLabel">Refresh Status Aktivasi</span>
                </button>
            </form>

            <div class="ssh-panel">
                <div class="ssh-head">
                    <span class="ssh-title"><i class="fas fa-terminal" style="margin-right: 6px; color: var(--primary-color);"></i>Perintah Pemulihan via SSH VPS (Opsional)</span>
                    <button type="button" class="btn-copy" id="btnCopySshCmd">
                        <i class="fas fa-copy"></i>
                        <span>Salin</span>
                    </button>
                </div>
                <pre class="ssh-cmd" id="sshCmdText">panelxray-license-sync refresh
panelxray-license-sync activate</pre>
            </div>
        </div>
    </div>

    <script>
        (function () {
            const form = document.getElementById('licenseRefreshForm');
            const btn = document.getElementById('btnRefreshLicense');
            const icon = document.getElementById('btnRefreshIcon');
            const label = document.getElementById('btnRefreshLabel');
            const feedback = document.getElementById('refreshFeedback');
            const feedbackText = document.getElementById('refreshFeedbackText');
            const statusBadge = document.getElementById('lockStatusBadge');
            const statusVal = document.getElementById('lockStatusVal');
            const msgText = document.getElementById('lockMessageText');

            function showFeedback(isSuccess, text) {
                if (!feedback || !feedbackText) return;
                feedback.className = 'feedback-box ' + (isSuccess ? 'is-success' : 'is-error');
                feedback.querySelector('i').className = isSuccess ? 'fas fa-circle-check' : 'fas fa-circle-exclamation';
                feedbackText.textContent = text;
            }

            form?.addEventListener('submit', async function (e) {
                e.preventDefault();
                if (!btn || btn.disabled) return;

                btn.disabled = true;
                icon?.classList.add('fa-spin');
                if (label) label.textContent = 'Memeriksa & Menyinkronkan Lisensi...';

                try {
                    const token = document.querySelector('meta[name="csrf-token"]')?.getAttribute('content') || '';
                    const res = await fetch(form.action, {
                        method: 'POST',
                        headers: {
                            'Accept': 'application/json',
                            'X-CSRF-TOKEN': token,
                            'X-Requested-With': 'XMLHttpRequest'
                        }
                    });
                    const data = await res.json().catch(() => ({}));

                    if (res.ok && data.ok) {
                        showFeedback(true, data.message || 'Lisensi aktif! Mengarahkan ke halaman login...');
                        if (statusBadge) {
                            statusBadge.style.background = '#059669';
                            statusBadge.innerHTML = '<i class="fas fa-circle-check"></i><span>AKTIF &bull; TERVERIFIKASI</span>';
                        }
                        if (statusVal) statusVal.textContent = 'ACTIVE';
                        setTimeout(() => {
                            window.location.href = data.redirect || @json($loginUrl);
                        }, 700);
                        return;
                    }

                    if (data.status && statusBadge) {
                        statusBadge.innerHTML = '<i class="fas fa-lock"></i><span>SOFT-LOCK &bull; ' + String(data.status) + '</span>';
                    }
                    if (data.status && statusVal) statusVal.textContent = String(data.status);
                    if (data.message && msgText) msgText.textContent = String(data.message);
                    showFeedback(false, data.message || 'Status lisensi masih belum aktif. Pastikan lisensi aktif di belajaridn.id lalu coba lagi.');
                } catch (err) {
                    showFeedback(false, 'Gagal menghubungi server panel untuk menyegarkan lisensi. Coba muat ulang halaman.');
                } finally {
                    btn.disabled = false;
                    icon?.classList.remove('fa-spin');
                    if (label) label.textContent = 'Refresh Status Aktivasi';
                }
            });

            document.getElementById('btnCopySshCmd')?.addEventListener('click', function () {
                const txt = document.getElementById('sshCmdText')?.textContent || '';
                if (!txt) return;
                navigator.clipboard?.writeText(txt);
                const orig = this.innerHTML;
                this.innerHTML = '<i class="fas fa-check"></i><span>Tersalin</span>';
                setTimeout(() => { this.innerHTML = orig; }, 1500);
            });
        })();
    </script>
</body>
</html>
