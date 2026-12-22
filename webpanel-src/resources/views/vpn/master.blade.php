@extends('layouts.app')

@section('content')
<style>
/* Menghilangkan radius sudut pada tombol di dalam form di tengah grup */
.btn-group-sm > form:not(:last-child) > .btn {
    border-top-right-radius: 0;
    border-bottom-right-radius: 0;
}

.btn-group-sm > form:not(:first-child) > .btn {
    border-top-left-radius: 0;
    border-bottom-left-radius: 0;
    border-left: 0; /* Menghilangkan border ganda */
}

/* Jika tombol pertama bukan form tapi setelahnya ada form */
.btn-group-sm > .btn:first-child:not(:last-child) {
    border-top-right-radius: 0;
    border-bottom-right-radius: 0;
}

/* Merapikan tabel detail di dalam SweetAlert */
#swal2-html-container table td {
    padding-top: 5px !important;
    padding-bottom: 5px !important;
    padding-left: 0 !important;
    vertical-align: top;
}

#swal2-html-container table td:first-child {
    width: 130px !important;
    font-weight: 600;
    color: var(--nm-text);
    white-space: nowrap;
}

/* Gaya Tombol Tabel Minimalis */
.btn-group-sm > .btn, 
.btn-group-sm > form > .btn {
    background: var(--nm-accent-soft) !important;
    border: 1px solid #e2e8f0 !important;
    color: #4a5568 !important;
    font-size: 0.75rem !important;
}

/* Efek Hover Lembut */
.btn-group-sm > .btn:hover, 
.btn-group-sm > form > .btn:hover {
    background: var(--nm-accent-soft) !important;
    color: var(--nm-text) !important;
}

/* Khusus Tombol Hapus saat Hover */
.btn-group-sm .btn-delete:hover {
    color: #e53e3e !important;
    background: #fff5f5 !important;
    border-color: #feb2b2 !important;
}
</style>

<div class="container py-4">
    <div class="row mb-4 align-items-center">
        <div class="col-md-6">
            <h2 class="fw-bold mb-0 text-uppercase"><i class="fas fa-database text-primary me-2"></i> Master Data VPN</h2>
            </div>
            </div>
            <div class="row mb-3">
            <div class="col-12">
            <div class="d-flex gap-2 flex-wrap">
                <button class="btn btn-outline-secondary protocol-tab active" data-proto="all">Semua</button>
                <button class="btn btn-outline-secondary protocol-tab" data-proto="ssh">SSH</button>
                <button class="btn btn-outline-secondary protocol-tab" data-proto="zvpn">ZVPN</button>
                <button class="btn btn-outline-secondary protocol-tab" data-proto="vless">VLESS</button>
                <button class="btn btn-outline-secondary protocol-tab" data-proto="vmess">VMess</button>
                <button class="btn btn-outline-secondary protocol-tab" data-proto="trojan">Trojan</button>
                <button class="btn btn-outline-secondary protocol-tab" data-proto="ovpn">OpenVPN</button>
            </div>
            </div>
            </div>
    </div>

    <div class="card shadow-sm border-0">
        <div class="card-body">
            <div class="table-responsive">
                <table class="table table-hover table-sm table-borderless align-middle mb-0" id="masterTable">
                    <thead class="table-light">
                        <tr>
                            <th class="ps-3 py-2">No.</th>
                            <th class="py-2">Protokol</th>
                            <th class="py-2">Username</th>
                            <th class="py-2">Status</th>
                            <th class="py-2">Limit IP</th>
                            <th class="py-2">Kedaluwarsa</th>
                            <th class="text-end pe-3 py-2">Aksi</th>
                        </tr>
                    </thead>
                    <tbody>
                        @foreach($parsedUsers as $index => $user)
                        <tr class="account-row border-bottom">
                            <td class="ps-3 text-muted py-2" data-label="No.">{{ $index + 1 }}</td>
                            <td class="py-2" data-label="Protokol"><span class="badge bg-secondary text-uppercase proto-badge">{{ $user['service'] }}</span></td>
                            <td class="fw-bold text-primary py-2" data-label="Username">{{ $user['username'] }}</td>
                            <td class="py-2" data-label="Status">
                                @if($user['active'] == 1)
                                    <span class="badge bg-success">Aktif</span>
                                @else
                                    <span class="badge bg-danger">Disuspend</span>
                                @endif
                            </td>
                            <td class="py-2 fw-medium text-secondary" data-label="Limit IP">{{ $user['ip_limit'] ?? 1 }}</td>
                            <td class="py-2 text-secondary" data-label="Kedaluwarsa">
                                @php
                                    $expStr = $user['expires_at'] ?? '';
                                    if (!empty($expStr)) {
                                        $expDate = \Carbon\Carbon::parse($expStr);
                                        $isExpired = $expDate->isPast();
                                        $formattedExp = $expDate->format('d M Y');
                                    } else {
                                        $isExpired = false;
                                        $formattedExp = '-';
                                    }
                                    
                                    $createdStr = $user['created_at'] ?? '';
                                    $formattedCreated = !empty($createdStr) ? \Carbon\Carbon::parse($createdStr)->format('d M Y') : '-';
                                @endphp
                                @if($isExpired)
                                    <span class="badge bg-danger">Expired</span>
                                @else
                                    {{ $formattedExp }}
                                @endif
                            </td>
                            <td class="text-end pe-3 py-2" data-label="Aksi">
                                <div class="btn-group btn-group-sm">
                                    <button type="button" class="btn btn-outline-info" onclick="viewConfig('{{ $user['service'] }}', '{{ $user['username'] }}')" title="Lihat Konfigurasi">
                                        <i class="fas fa-qrcode"></i>
                                    </button>
                                @if($user['active'] == 1)
                                <form action="{{ route('vpn.suspend', [$user['service'], $user['username']]) }}" method="POST" class="d-inline mb-0">
                                    @csrf
                                    <button type="submit" class="btn btn-outline-warning" title="Suspend Akun">
                                        <i class="fas fa-ban"></i>
                                    </button>
                                </form>
                                @else
                                <form action="{{ route('vpn.unsuspend', [$user['service'], $user['username']]) }}" method="POST" class="d-inline mb-0">
                                    @csrf
                                    <button type="submit" class="btn btn-outline-success" title="Aktifkan Kembali">
                                        <i class="fas fa-play"></i>
                                    </button>
                                </form>
                                @endif
                                <form action="{{ route('vpn.delete', [$user['service'], $user['username']]) }}" method="POST" class="d-inline mb-0">
                                    @csrf
                                    <button type="button" class="btn btn-outline-danger btn-delete" data-user="{{ $user['username'] }}" title="Hapus Akun">
                                        <i class="fas fa-trash"></i>
                                    </button>
                                </form>
                                </div>
                            </td>
                        </tr>
                        @endforeach
                    </tbody>
                </table>
            </div>
        </div>
    </div>
</div>

<!-- DataTables -->
<link rel="stylesheet" href="https://cdn.datatables.net/1.13.4/css/dataTables.bootstrap5.min.css">
<script src="https://code.jquery.com/jquery-3.6.0.min.js"></script>
<script src="https://cdn.datatables.net/1.13.4/js/jquery.dataTables.min.js"></script>
<script src="https://cdn.datatables.net/1.13.4/js/dataTables.bootstrap5.min.js"></script>

<script>
    $(document).ready(function() {
        $('#masterTable').DataTable({
            language: {
                search: "Cari Data:",
                lengthMenu: "Tampilkan _MENU_ data",
                info: "Menampilkan _START_ sampai _END_ dari _TOTAL_ data",
                paginate: {
                    first: "Awal",
                    last: "Akhir",
                    next: "Lanjut",
                    previous: "Kembali"
                }
            }
        });

        // Handle Delete Confirmation
        $('.btn-delete').on('click', function(e) {
            e.preventDefault();
            const form = $(this).closest('form');
            const username = $(this).data('user');
            
            Swal.fire({
                title: 'Hapus Akun?',
                text: `Akun ${username} akan dihapus permanen!`,
                icon: 'warning',
                showCancelButton: true,
                confirmButtonColor: '#d33',
                cancelButtonColor: '#3085d6',
                confirmButtonText: 'Ya, Hapus!',
                cancelButtonText: 'Batal'
            }).then((result) => {
                if (result.isConfirmed) {
                    form.submit();
                }
            });
        });

        // Protocol filter tabs
        $('.protocol-tab').on('click', function() {
            const proto = $(this).data('proto');
            $('.protocol-tab').removeClass('active btn-primary').addClass('btn-outline-secondary');
            $(this).addClass('active btn-primary').removeClass('btn-outline-secondary');
            const table = $('#masterTable').DataTable();
            if (proto === 'all') {
                table.column(1).search('').draw();
            } else {
                table.column(1).search('^' + proto + '$', true, false).draw();
            }
        });
    });

    function viewConfig(protocol, username) {
        Swal.fire({
            title: 'Memuat...',
            text: 'Sedang mengambil konfigurasi akun',
            allowOutsideClick: false,
            didOpen: () => {
                Swal.showLoading();
            }
        });

        fetch(`/vpn/${protocol}/config/${username}`)
            .then(response => response.json())
            .then(data => {
                if(data.error) {
                    Swal.fire('Error', data.error, 'error');
                } else if (data.config && typeof data.config === 'object') {
                    const info = data.config;

                    // Store bugs from server response for dynamic dropdown rendering
                    window._bugs = info.bugs || [];

                    window.generateVpnLink = function(sniType) {
                        let addr = info.domain;
                        let host = info.domain;
                        let sni = info.domain;
                        let label = info.username;

                        // Bug lookup: key by both id and name for flexibility
                        const bugs = window._bugs || info.bugs || [];
                        const bugMap = {};
                        bugs.forEach(b => { if (b.id) bugMap[b.id] = b; if (b.name) bugMap[b.name] = b; });
                        const bug = bugMap[sniType];
                        if (bug) {
                            sni = bug.host || info.domain;
                            label = info.username + " (" + (bug.label || bug.name || sniType) + ")";
                            const bugType = (bug.type_raw || bug.type || 'sni').toLowerCase();
                            if (bugType === 'ws' || bugType === 'wc') host = bug.host || info.domain;
                        }
                        document.querySelectorAll('#sniSelector option').forEach(function (o) {
                            if (o.value === sniType) o.selected = true;
                        });
                        
                        let genLink = '';
                        if (protocol === 'vmess') {
                            const vmessObj = {
                                "v": "2",
                                "ps": label,
                                "add": addr,
                                "port": "443",
                                "id": info.uuid,
                                "aid": "0",
                                "net": "ws",
                                "path": "/vmess",
                                "type": "none",
                                "host": host,
                                "tls": "tls",
                                "sni": sni,
                                "allowInsecure": true
                            };
                            genLink = "vmess://" + btoa(JSON.stringify(vmessObj));
                        } else if (protocol === 'vless') {
                            genLink = `vless://${info.uuid}@${addr}:443?path=/vless&security=tls&encryption=none&type=ws&host=${host}&sni=${sni}#${label}`;
                        } else if (protocol === 'trojan') {
                            genLink = `trojan://${info.uuid}@${addr}:443?path=/trojan-ws&security=tls&type=ws&host=${host}&sni=${sni}#${label}`;
                        } else {
                            genLink = `ss://${info.uuid}@${addr}:443#${label}`;
                        }
                        return genLink;
                    };

                    window.updateConfigModal = function() {
                        const sniType = document.getElementById('sniSelector').value;
                        const newLink = window.generateVpnLink(sniType);
                        document.getElementById('swalConfigLink').value = newLink;
                        const qrUrl = `https://api.qrserver.com/v1/create-qr-code/?size=250x250&data=${encodeURIComponent(newLink)}`;
                        document.getElementById('swalQrCode').src = qrUrl;
                    };
                    
                    let link = window.generateVpnLink(info.sni || '');
                    const qrUrl = `https://api.qrserver.com/v1/create-qr-code/?size=250x250&data=${encodeURIComponent(link)}`;
                    
                    let sniSelectorHtml = '';
                    if (protocol !== 'ssh' && protocol !== 'shadowsocks') {
                        const bugGroups = { sni: [], ws: [], wc: [] };
                        (window._bugs || []).forEach(b => {
                            const t = (b.type_raw || b.type || 'sni').toLowerCase();
                            if (!bugGroups[t]) bugGroups[t] = [];
                            bugGroups[t].push(b);
                        });
                        const mkOpt = (list) => list.map(b =>
                            `<option value="${b.id || b.name}" data-type="${b.type_raw || b.type || 'sni'}" data-host="${b.host}">${b.label || b.name} (${b.host})</option>`
                        ).join('');
                        const bugOpts = [
                            bugGroups.sni.length ? `<optgroup label="SNI — Beda Host Header">${mkOpt(bugGroups.sni)}</optgroup>` : '',
                            bugGroups.ws.length ? `<optgroup label="WS (WebSocket)">${mkOpt(bugGroups.ws)}</optgroup>` : '',
                            bugGroups.wc.length ? `<optgroup label="WC (Wildcard/Bug Domain)">${mkOpt(bugGroups.wc)}</optgroup>` : ''
                        ].join('');
                        sniSelectorHtml = `
                        <div class="mt-3 text-start">
                            <label class="form-label fw-bold text-secondary small mb-1">Pilih Mode SNI / Payload:</label>
                            <select id="sniSelector" class="form-select form-select-sm mb-2" onchange="window.updateConfigModal()">
                                <option value="">Tanpa konfigurasi (Default SNI)</option>
                                ${bugOpts}
                            </select>
                        </div>
                        `;
                    }

                    const htmlContent = `
                        <div class="text-center mb-3">
                            <img src="${qrUrl}" id="swalQrCode" alt="QR Code" class="img-fluid border p-2 rounded shadow-sm bg-white" style="max-width: 200px; transition: all 0.3s;">
                        </div>
                        <div class="text-start bg-body-tertiary p-3 rounded border">
                            <table class="table table-sm table-borderless mb-0">
                                <tr><td class="text-muted" width="110">Username</td><td class="fw-bold text-body">: ${info.username}</td></tr>
                                <tr><td class="text-muted">Pass / UUID</td><td class="fw-bold text-body font-monospace small">: <span style="user-select: all;">${info.uuid}</span></td></tr>
                                <tr><td class="text-muted">Protocol</td><td class="fw-bold text-body text-uppercase">: ${protocol}</td></tr>
                                <tr><td class="text-muted">Domain</td><td class="fw-bold text-body">: ${info.domain}</td></tr>
                                <tr><td class="text-muted">Limit IP</td><td class="fw-bold text-body">: ${info.ip_limit}</td></tr>
                                <tr><td class="text-muted">Quota</td><td class="fw-bold text-body">: ${info.quota == 0 ? 'Unlimited' : info.quota} GB</td></tr>
                            </table>
                        </div>
                        ${sniSelectorHtml}
                        <div class="mt-3 text-start">
                            <label class="form-label fw-bold text-secondary small mb-1">Link Konfigurasi (TLS):</label>
                            <textarea id="swalConfigLink" class="form-control font-monospace small bg-dark text-light" rows="3" readonly style="font-size:0.8rem; resize:none;">${link}</textarea>
                        </div>
                    `;
                    
                    Swal.fire({
                        title: `<span class="fw-bold"><i class="fas fa-qrcode text-primary me-2"></i>Detail ${protocol.toUpperCase()}</span>`,
                        html: htmlContent,
                        width: 500,
                        confirmButtonText: 'Tutup',
                        confirmButtonColor: '#0d6efd'
                    });
                } else {
                    // Fallback for old string response
                    Swal.fire({
                        title: `Konfigurasi ${username}`,
                        html: `<pre class="text-start bg-dark text-light p-3 rounded font-monospace" style="max-height: 300px; overflow-y: auto; font-size: 0.85rem; user-select: all;">${data.config}</pre>`,
                        width: 600,
                        confirmButtonText: 'Tutup'
                    });
                }
            })
            .catch(error => {
                Swal.fire('Error', 'Gagal mengambil konfigurasi dari server', 'error');
            });
    }
</script>
@endsection
