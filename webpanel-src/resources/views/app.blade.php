<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>VPN NETMEDIA - Web Panel</title>
    <link rel="icon" type="image/png" href="{{ asset('assets/img/favicon.png') }}">
    <script>
        (function () {
            try {
                var theme = localStorage.getItem('nm-theme') || 'system';
                var palette = localStorage.getItem('nm-palette') || 'crimson';
                var blur = localStorage.getItem('nm-blur');
                if (blur === null) blur = '10';
                var dark = theme === 'dark' || (theme === 'system' && window.matchMedia('(prefers-color-scheme: dark)').matches);
                var root = document.documentElement;
                root.setAttribute('data-bs-theme', dark ? 'dark' : 'light');
                root.setAttribute('data-nm-pref', theme);
                root.setAttribute('data-nm-palette', palette);
                root.style.setProperty('--nm-wp-blur', blur + 'px');
            } catch (e) { }
        })();
    </script>
    <link rel="preconnect" href="https://fonts.googleapis.com">
    <link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
    <link href="https://fonts.googleapis.com/css2?family=Outfit:wght@300;400;500;600;700&display=swap" rel="stylesheet">
    <link href="{{ asset('assets/css/bootstrap.min.css') }}" rel="stylesheet">
    <link href="{{ asset('assets/css/student-app.css') }}" rel="stylesheet">
    <link href="{{ asset('assets/css/netmedia-theme.css') }}" rel="stylesheet">
    <link rel="stylesheet" href="https://cdnjs.cloudflare.com/ajax/libs/font-awesome/6.4.0/css/all.min.css">
    <script src="https://cdn.jsdelivr.net/npm/sweetalert2@11"></script>
    <style>
        body {
            font-family: 'Outfit', sans-serif;
        }
        /* Container Utama Loader */
        .page-loader {
            position: fixed;
            top: 0;
            left: 0;
            right: 0;
            bottom: 0;
            background: rgba(255, 255, 255, 0.8);
            z-index: 9999;
            display: flex;
            align-items: center;
            justify-content: center;
            opacity: 0;
            pointer-events: none;
            transition: opacity 0.3s;
        }

        /* Status Aktif */
        .page-loader.active {
            opacity: 1;
            pointer-events: all;
        }

        /* Animasi Spinner (Lingkaran Berputar) */
        .spinner {
            width: 50px;
            height: 50px;
            border: 5px solid #e0e0e0;
            border-top: 5px solid var(--bs-primary);
            border-radius: 50%;
            animation: spin 1s linear infinite;
        }

        @keyframes spin {
            0% { transform: rotate(0deg); }
            100% { transform: rotate(360deg); }
        }

        /* Tema Gelap */
        [data-bs-theme="dark"] .page-loader {
            background: rgba(0, 0, 0, 0.8);
        }

        /* Tema SweetAlert2 Minimalis & Modern */
        .swal2-popup {
            border-radius: 16px !important;
            padding: 1.25rem !important; /* Dikurangi dari 2rem agar lebih lega di layar kecil */
            font-family: 'Outfit', sans-serif !important;
            width: 95% !important;
            max-width: 500px !important;
        }

        .swal2-title {
            font-size: 1.25rem !important;
            font-weight: 700 !important;
            padding: 0 !important;
            margin: 0 0 10px 0 !important;
        }

        .swal2-html-container {
            line-height: 1.6 !important;
            margin: 10px 0 15px 0 !important;
            padding: 0 !important;
            text-align: center !important;
        }

        .swal2-actions {
            margin-top: 15px !important;
            gap: 10px !important;
            width: 100% !important;
            display: flex !important;
            flex-direction: row !important; /* Mencegah tombol bertumpuk (column-reverse) */
            justify-content: center !important;
        }

        .swal2-confirm, .swal2-cancel {
            border-radius: 10px !important;
            padding: 0.6rem 1.5rem !important;
            font-weight: 600 !important;
            flex: 1 !important; /* Membuat lebar tombol seimbang */
            margin: 0 !important;
        }

        .swal2-confirm {
            box-shadow: 0 4px 6px -1px rgba(13, 110, 253, 0.2) !important;
        }

        .swal2-cancel {
            border: 1px solid var(--nm-border) !important;
        }

        .swal2-html-container .bg-light table td,
        .swal2-html-container .mt-3 {
            font-size: 0.875rem !important; /* Setara 14px */
            line-height: 1.5 !important;
        }

        /* Gaya Bootstrap Modal Minimalis (selaras dengan SweetAlert) */
        .modal-content {
            border-radius: 16px !important;
            border: none !important;
            box-shadow: 0 10px 25px rgba(0, 0, 0, 0.1) !important;
        }
        .modal-header {
            background: transparent !important;
            border-bottom: none !important;
            padding: 2rem 2rem 0.5rem 2rem !important;
        }
        .modal-title {
            font-size: 1.5rem !important;
            font-weight: 700 !important;
        }
        .modal-body {
            padding: 1.5rem 2rem !important;
        }
        .modal-body label {
            font-weight: 500;
        }
        .modal-footer {
            border-top: none !important;
            padding: 0.5rem 2rem 2rem 2rem !important;
        }
        .modal-content .btn-primary {
            border-radius: 10px !important;
            padding: 0.625rem 1.5rem !important;
            font-weight: 600 !important;
            border: none !important;
            box-shadow: 0 4px 6px -1px rgba(13, 110, 253, 0.2) !important;
            transition: all 0.2s ease !important;
        }
        .modal-content .btn-primary:hover {
            transform: translateY(-1px);
            box-shadow: 0 6px 10px -1px rgba(13, 110, 253, 0.3) !important;
        }
        .modal-content .btn-light, .modal-content .btn-secondary {
            border-radius: 10px !important;
            padding: 0.625rem 1.5rem !important;
            font-weight: 600 !important;
            border: none !important;
        }
        .modal-header .btn-close {
            margin-right: -0.5rem;
            margin-top: -0.5rem;
        }

        /* Transformasi Tabel Menjadi Kartu pada Mobile */
        @media (max-width: 768px) {
            .table, 
            .table tbody, 
            .table tr, 
            .table td {
                display: block;
                width: 100%;
            }

            .table thead {
                display: none; /* Sembunyikan header kolom */
            }

            .account-row {
                border-radius: 12px;
                margin-bottom: 1.25rem;
                padding: 1rem;
                position: relative;
            }

            .account-row td {
                display: flex;
                justify-content: space-between;
                align-items: center;
                border: none !important;
                padding: 0.6rem 0 !important;
                text-align: right;
                font-size: 0.9rem;
            }

            /* Membuat label otomatis jika ada atribut data-label di HTML */
            .account-row td::before {
                content: attr(data-label);
                font-weight: 600;
                text-align: left;
                font-size: 0.8rem;
                text-transform: uppercase;
                margin-right: 1rem;
            }

            /* Baris terakhir (biasanya tombol aksi) */
            .account-row td:last-child {
                margin-top: 0.8rem;
                padding-top: 1rem !important;
                border-top: 1px dashed var(--nm-border) !important;
                justify-content: center;
            }
        }

        /* Optimalisasi Jarak pada Layar Sangat Kecil (Smartphone < 576px) */
        @media (max-width: 576px) {
            .main-content {
                padding: 60px 10px 10px 10px !important; /* Kurangi padding kiri/kanan menjadi 10px */
            }
            .container {
                padding-left: 0 !important;
                padding-right: 0 !important;
            }
            .card {
                border-radius: 12px !important;
            }
            .card-body {
                padding: 1rem 0.75rem !important;
            }
        }

        @keyframes sidebarPulse {
            0% { box-shadow: 0 0 0 0 rgba(13, 71, 161, 0.4); border-right: 4px solid var(--primary-color); }
            50% { box-shadow: 0 0 20px 10px rgba(13, 71, 161, 0.2); border-right: 4px solid var(--accent-color); }
            100% { box-shadow: 0 0 0 0 rgba(13, 71, 161, 0); border-right: 4px solid transparent; }
        }
        .sidebar-highlight {
            animation: sidebarPulse 1.5s ease-in-out 2;
        }
    </style>
</head>
<body class="bg-body-tertiary">
<div class="page-loader active" id="pageLoader">
    <div class="spinner"></div>
</div>

@if(Auth::check())
<nav class="navbar navbar-expand fixed-top shadow-sm px-2 px-sm-3 px-md-4 bg-body border-bottom" style="z-index: 1030; top: 0;">
    <div class="d-flex align-items-center gap-2 gap-md-3 min-w-0">
        <button class="btn btn-link link-body-emphasis d-md-none text-decoration-none p-0" id="sidebarToggle">
            <i class="fas fa-bars fs-4"></i>
        </button>
        <div class="navbar-brand d-flex align-items-center gap-2 text-primary fw-bold m-0">
            <img src="{{ asset('assets/img/netmedia-logo.png') }}" alt="NETMEDIA" class="nm-brand-logo">
            <span class="nm-brand-text">VPN <span class="nm-brand-accent">NETMEDIA</span> <span class="fw-light text-secondary fs-6 d-none d-sm-inline">| Panel Admin</span></span>
        </div>
    </div>
        <div class="ms-auto d-flex align-items-center gap-1 gap-sm-2 flex-shrink-0">
            @php
                $unreadCount = Auth::user()->notifications()->where('is_read', false)->count();
            @endphp

            <!-- Shortcut 1: Pilih Tema (Palette) -->
            <div class="dropdown">
                <button class="nm-theme-btn" type="button" data-bs-toggle="dropdown" aria-expanded="false" title="Pilih tema warna" id="nmPaletteBtn">
                    <i class="fas fa-palette"></i>
                </button>
                <ul class="dropdown-menu dropdown-menu-end nm-theme-menu" id="nmPaletteMenu">
                    <li><h6 class="dropdown-header small">Palet Tema</h6></li>
                    <li><button type="button" class="dropdown-item d-flex align-items-center gap-2" data-nm-palette="crimson"><span class="nm-swatch" style="background:#e11d48;"></span> Crimson Eclipse</button></li>
                    <li><button type="button" class="dropdown-item d-flex align-items-center gap-2" data-nm-palette="wisteria"><span class="nm-swatch" style="background:#a855f7;"></span> Wisteria Butterfly</button></li>
                    <li><button type="button" class="dropdown-item d-flex align-items-center gap-2" data-nm-palette="obsidian"><span class="nm-swatch" style="background:#38bdf8;"></span> Obsidian Mist &amp; Coral</button></li>
                </ul>
            </div>

            <!-- Shortcut 2: Setting Blur Wallpaper -->
            <div class="dropdown">
                <button class="nm-theme-btn" type="button" data-bs-toggle="dropdown" aria-expanded="false" title="Atur blur wallpaper" id="nmBlurBtn">
                    <i class="fas fa-droplet"></i>
                </button>
                <ul class="dropdown-menu dropdown-menu-end nm-theme-menu" id="nmBlurMenu">
                    <li><h6 class="dropdown-header small">Blur Wallpaper</h6></li>
                    <li><button type="button" class="dropdown-item d-flex align-items-center justify-content-between" data-nm-blur="0"><span>Tanpa Blur</span><small class="opacity-75">0px</small></button></li>
                    <li><button type="button" class="dropdown-item d-flex align-items-center justify-content-between" data-nm-blur="6"><span>Ringan</span><small class="opacity-75">6px</small></button></li>
                    <li><button type="button" class="dropdown-item d-flex align-items-center justify-content-between" data-nm-blur="10"><span>Sedang</span><small class="opacity-75">10px</small></button></li>
                    <li><button type="button" class="dropdown-item d-flex align-items-center justify-content-between" data-nm-blur="16"><span>Kuat</span><small class="opacity-75">16px</small></button></li>
                </ul>
            </div>

            <!-- Shortcut 3: Light / Dark / Auto Mode -->
            <div class="dropdown">
                <button class="nm-theme-btn" type="button" data-bs-toggle="dropdown" aria-expanded="false" title="Mode tampilan" id="nmThemeBtn">
                    <i class="fas fa-circle-half-stroke"></i>
                </button>
                <ul class="dropdown-menu dropdown-menu-end nm-theme-menu" id="nmThemeMenu">
                    <li><h6 class="dropdown-header small">Mode Tampilan</h6></li>
                    <li><button type="button" class="dropdown-item d-flex align-items-center gap-2" data-nm-theme="light"><i class="fas fa-sun"></i> Terang (Light)</button></li>
                    <li><button type="button" class="dropdown-item d-flex align-items-center gap-2" data-nm-theme="dark"><i class="fas fa-moon"></i> Gelap (Dark)</button></li>
                    <li><button type="button" class="dropdown-item d-flex align-items-center gap-2" data-nm-theme="system"><i class="fas fa-desktop"></i> Auto (Sistem)</button></li>
                </ul>
            </div>

            <a href="{{ route('notifications.index') }}" class="btn btn-link text-decoration-none link-body-emphasis position-relative p-0 px-1">
                <i class="fas fa-bell fs-5"></i>
                @if($unreadCount > 0)
              <span class="position-absolute top-0 start-100 translate-middle badge rounded-pill bg-danger" style="font-size: 0.65rem;">
                  {{ $unreadCount > 99 ? '99+' : $unreadCount }}
              </span>
              @endif
          </a>
          <form action="{{ route('logout') }}" method="POST" class="m-0">
            @csrf
            <button type="submit" class="btn btn-sm btn-outline-danger d-flex align-items-center gap-1 px-2 px-sm-3">
                <i class="fas fa-sign-out-alt"></i> <span class="d-none d-sm-inline">Logout</span>
            </button>
        </form>
    </div>
</nav>

<div class="app-container" style="padding-top: 0;">
    <div class="sidebar" id="sidebar">
            <div class="sidebar-header d-flex align-items-center gap-3">
                <div class="user-avatar rounded-circle d-flex align-items-center justify-content-center fw-bold text-white bg-primary" style="width: 40px; height: 40px; text-transform: uppercase;">
                  {{ substr(Auth::user()->name, 0, 1) }}
                </div>
                <div class="user-info">
                    <div class="fw-bold text-body">{{ Auth::user()->name }}</div>
                    <div class="text-muted small">{{ Auth::user()->role === 'admin' ? 'Administrator' : 'Customer' }}</div>
                </div>
            </div>
            <div class="px-3 mb-3">
                <div class="nm-wallet-card p-2 text-center">
                    <div class="text-secondary small mb-1">Saldo Akun</div>
                    <div class="fw-bold text-body mb-2">Rp {{ number_format(Auth::user()->balance, 0, ',', '.') }}</div>
                    <a href="{{ route('wallet.index') }}" class="btn btn-sm btn-primary w-100"><i class="fas fa-plus-circle me-1"></i>Top Up</a>
                </div>
            </div>
          <div class="menu-list">
              <div class="menu-group">
                <a href="{{ route('dashboard') }}" class="menu-item {{ request()->routeIs('dashboard') ? 'active' : '' }}">
                    <i class="fas fa-home"></i> <span>Dashboard</span>
                </a>
                @if(Auth::user()->role === 'admin')
                <a href="{{ route('vpn.master') }}" class="menu-item {{ request()->routeIs('vpn.master') ? 'active' : '' }}">
                    <i class="fas fa-database text-info"></i> <span>Master Data VPN</span>
                </a>
                  <a href="{{ route('admin.users') }}" class="menu-item {{ request()->routeIs('admin.users') ? 'active' : '' }}">
                      <i class="fas fa-users text-warning"></i> <span>Manajemen User</span>
                  </a>
                  <a href="{{ route('admin.finance') }}" class="menu-item {{ request()->routeIs('admin.finance') ? 'active' : '' }}">
                      <i class="fas fa-chart-line text-success"></i> <span>Keuangan & Topup</span>
                  </a>
                  <a href="{{ route('admin.orders') }}" class="menu-item {{ request()->routeIs('admin.orders') ? 'active' : '' }}">
                      <i class="fas fa-shopping-cart text-info"></i> <span>Daftar Pesanan</span>
                  </a>
                  <a href="{{ route('admin.vouchers') }}" class="menu-item {{ request()->routeIs('admin.vouchers') ? 'active' : '' }}">
                      <i class="fas fa-ticket-alt text-danger"></i> <span>Kelola Voucher</span>
                  </a>
                  <a href="{{ route('admin.bot.users') }}" class="menu-item {{ request()->routeIs('admin.bot.users') ? 'active' : '' }}">
                      <i class="fab fa-telegram-plane text-info"></i> <span>Kelola Bot Telegram</span>
                  </a>
                  <a href="{{ route('admin.settings') }}" class="menu-item {{ request()->routeIs('admin.settings') ? 'active' : '' }}">
                      <i class="fas fa-cog text-secondary"></i> <span>Pengaturan Sistem</span>
                  </a>
                  @endif
                  <a href="{{ route('wallet.index') }}" class="menu-item {{ request()->routeIs('wallet.index') ? 'active' : '' }}">
                      <i class="fas fa-wallet text-success"></i> <span>Keuangan (Wallet)</span>
                  </a>
                  <a href="{{ route('profile') }}" class="menu-item {{ request()->routeIs('profile') ? 'active' : '' }}">
                      <i class="fas fa-user-circle text-primary"></i> <span>Profil Pengguna</span>
                  </a>
            </div>

            <div class="menu-group">
                <div class="menu-header">Kelola VPN</div>
                <a href="{{ route('vpn.index', 'vmess') }}" class="menu-item {{ request()->is('vpn/vmess*') ? 'active' : '' }}"><i class="fas fa-satellite-dish"></i> VMess</a>
                <a href="{{ route('vpn.index', 'vless') }}" class="menu-item {{ request()->is('vpn/vless*') ? 'active' : '' }}"><i class="fas fa-shield-alt"></i> VLESS</a>
                <a href="{{ route('vpn.index', 'trojan') }}" class="menu-item {{ request()->is('vpn/trojan*') ? 'active' : '' }}"><i class="fas fa-horse"></i> Trojan</a>
                @if(config('protocols.shadowsocks'))
                <a href="{{ route('vpn.index', 'shadowsocks') }}" class="menu-item {{ request()->is('vpn/shadowsocks*') ? 'active' : '' }}"><i class="fas fa-moon"></i> Shadowsocks</a>
                @endif
                <a href="{{ route('vpn.index', 'ssh') }}" class="menu-item {{ request()->is('vpn/ssh*') ? 'active' : '' }}"><i class="fas fa-terminal"></i> SSH</a>
                <a href="{{ route('vpn.index', 'zvpn') }}" class="menu-item {{ request()->is('vpn/zvpn*') ? 'active' : '' }}"><i class="fas fa-bolt"></i> ZVPN</a>
            </div>
            <div class="menu-group">
                <div class="menu-header">Layanan Lain</div>
                <a href="{{ route('services.index') }}" class="menu-item {{ request()->is('services*') ? 'active' : '' }}"><i class="fas fa-layer-group"></i> Layanan Sistem</a>
                <a href="/status" target="_blank" rel="noopener" class="menu-item"><i class="fas fa-chart-line"></i> Halaman Status</a>
                <a href="/diag" class="menu-item {{ request()->is('diag*') ? 'active' : '' }}"><i class="fas fa-stethoscope"></i> Diagnostik</a>
            </div>
        </div>
    </div>
@endif

    <!-- Main Content -->
    <div class="{{ Auth::check() ? 'main-content position-relative' : '' }}">
        @if(Auth::check())<div class="main-background"></div>@endif
        <div class="container-fluid position-relative px-2 px-sm-3 px-md-4 py-3 py-md-4">
            @yield('content')
        </div>
    </div>
    
    @if(Auth::check())
    <div class="sidebar-overlay" id="sidebarOverlay"></div>
    @endif
    
</div>

@stack('modals')

<script src="https://cdn.jsdelivr.net/npm/bootstrap@5.3.0/dist/js/bootstrap.bundle.min.js"></script>
<script>
    window.addEventListener('load', function() {
        const loader = document.getElementById('pageLoader');
        if (loader) {
            loader.classList.remove('active');
        }
    });

    document.addEventListener('DOMContentLoaded', function() {
        const loader = document.getElementById('pageLoader');
        const links = document.querySelectorAll('a:not([target="_blank"]):not([href^="#"]):not([href^="javascript:"])');
        
        links.forEach(link => {
            link.addEventListener('click', function(e) {
                if(e.ctrlKey || e.metaKey || e.shiftKey) return; // Allow open in new tab
                if (loader) {
                    loader.classList.add('active');
                }
            });
        });

        // Keep form submission loader as well
        const forms = document.querySelectorAll('form');
        forms.forEach(form => {
            form.addEventListener('submit', function() {
                if (loader && !form.classList.contains('no-loader')) {
                    loader.classList.add('active');
                }
            });
        });

        const sidebarToggle = document.getElementById('sidebarToggle');
        const sidebar = document.getElementById('sidebar');
        const overlay = document.getElementById('sidebarOverlay');

        if(sidebarToggle && sidebar && overlay) {
            sidebarToggle.addEventListener('click', function() {
                sidebar.classList.toggle('active');
                overlay.classList.toggle('active');
            });
            overlay.addEventListener('click', function() {
                sidebar.classList.remove('active');
                overlay.classList.remove('active');
            });
        }
    });
</script>

@if(session('sweet_success'))
<script>
    Swal.fire({
        icon: 'success',
        title: 'Berhasil',
        text: {!! json_encode(session('sweet_success')) !!},
        timer: 3000,
        showConfirmButton: false
    });
</script>
@endif

@if(session('sweet_error'))
<script>
    Swal.fire({
        icon: 'error',
        title: 'Gagal',
        text: {!! json_encode(session('sweet_error')) !!}
    });
</script>
@endif

@stack('scripts')
<script>
    (function () {
        var THEME_KEY = 'nm-theme';
        var PALETTE_KEY = 'nm-palette';
        var BLUR_KEY = 'nm-blur';
        var mq = window.matchMedia('(prefers-color-scheme: dark)');
        var root = document.documentElement;

        function applyTheme(pref) {
            var dark = pref === 'dark' || (pref === 'system' && mq.matches);
            root.setAttribute('data-bs-theme', dark ? 'dark' : 'light');
            root.setAttribute('data-nm-pref', pref);
            document.querySelectorAll('[data-nm-theme]').forEach(function (el) {
                el.classList.toggle('active', el.getAttribute('data-nm-theme') === pref);
            });
        }

        function applyPalette(palette) {
            root.setAttribute('data-nm-palette', palette);
            document.querySelectorAll('[data-nm-palette]').forEach(function (el) {
                el.classList.toggle('active', el.getAttribute('data-nm-palette') === palette);
            });
        }

        function applyBlur(px) {
            root.style.setProperty('--nm-wp-blur', px + 'px');
            document.querySelectorAll('[data-nm-blur]').forEach(function (el) {
                el.classList.toggle('active', el.getAttribute('data-nm-blur') === String(px));
            });
        }

        function saveAndRun(key, val, fn) {
            try { localStorage.setItem(key, val); } catch (e) { }
            fn(val);
        }

        document.querySelectorAll('[data-nm-theme]').forEach(function (el) {
            el.addEventListener('click', function () { saveAndRun(THEME_KEY, el.getAttribute('data-nm-theme'), applyTheme); });
        });
        document.querySelectorAll('[data-nm-palette]').forEach(function (el) {
            el.addEventListener('click', function () { saveAndRun(PALETTE_KEY, el.getAttribute('data-nm-palette'), applyPalette); });
        });
        document.querySelectorAll('[data-nm-blur]').forEach(function (el) {
            el.addEventListener('click', function () { saveAndRun(BLUR_KEY, el.getAttribute('data-nm-blur'), applyBlur); });
        });

        mq.addEventListener('change', function () {
            var pref = 'system';
            try { pref = localStorage.getItem(THEME_KEY) || 'system'; } catch (e) { }
            if (pref === 'system') applyTheme(pref);
        });

        var curTheme = 'system', curPalette = 'crimson', curBlur = '10';
        try {
            curTheme = localStorage.getItem(THEME_KEY) || 'system';
            curPalette = localStorage.getItem(PALETTE_KEY) || 'crimson';
            var savedBlur = localStorage.getItem(BLUR_KEY);
            if (savedBlur !== null) curBlur = savedBlur;
        } catch (e) { }

        applyTheme(curTheme);
        applyPalette(curPalette);
        applyBlur(curBlur);
    })();
</script>
</body>
</html>
