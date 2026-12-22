@extends('layouts.app')

@section('content')
<!-- Hero Section (Terpisah Rapi, Tanpa Overlap) -->
<div class="mb-3 mb-md-4">
    <div class="nm-hero-banner rounded-4 px-3 py-3 px-sm-4 py-sm-4 text-white shadow-sm overflow-hidden position-relative">
        <!-- Decorative Pattern -->
        <div style="position: absolute; inset: 0; opacity: 0.08; background-image: radial-gradient(#fff 1px, transparent 1px); background-size: 20px 20px; pointer-events: none;"></div>
        <div style="position: absolute; bottom: -70px; right: -40px; width: 220px; height: 220px; background: rgba(255,255,255,0.10); border-radius: 50%; pointer-events: none;"></div>

        <div class="position-relative z-1 d-flex flex-column flex-sm-row align-items-start align-items-sm-center justify-content-between gap-2">
            <div>
                <h1 class="fw-bold mb-1 text-white nm-hero-title">
                    Selamat Datang, {{ Auth::user()->name }}
                </h1>
                <div class="d-flex flex-wrap align-items-center gap-2 text-white-50 nm-hero-meta">
                    @if(filled(Auth::user()->tg_id))
                        <span class="badge bg-dark bg-opacity-25 text-white fw-normal px-2 py-1">
                            <i class="fab fa-telegram-plane me-1"></i> ID: {{ Auth::user()->tg_id }}
                        </span>
                    @else
                        <span class="badge bg-dark bg-opacity-25 text-white-50 fw-normal px-2 py-1">
                            <i class="fab fa-telegram-plane me-1"></i> Telegram belum terhubung
                        </span>
                    @endif
                    <span class="badge bg-light bg-opacity-25 text-white fw-semibold px-2 py-1">
                        <i class="fas fa-shield-halved me-1"></i> {{ Auth::user()->role === 'admin' ? 'Akses Administrator' : 'Akun Customer' }}
                    </span>
                </div>
            </div>
            <a href="{{ route('vpn.create', 'vmess') }}" class="btn btn-light btn-sm fw-semibold px-3 py-2 d-none d-md-inline-flex align-items-center gap-2 flex-shrink-0" style="color: var(--nm-accent-deep);">
                <i class="fas fa-plus-circle"></i> Buat Akun Baru
            </a>
        </div>
    </div>
</div>

<!-- Stats Cards (6-column grid on desktop) -->
<div class="row g-2 g-sm-3 g-lg-4 mb-4">
    <!-- Card 1: VMess -->
    <div class="col-6 col-lg-2">
        <div class="card border-0 shadow-sm h-100 overflow-hidden lift-hover">
            <div class="card-body p-3 p-md-4">
                <div class="d-flex justify-content-between align-items-center gap-2">
                    <div class="min-w-0">
                        <h2 class="fw-bold text-body mb-0 nm-stat-number">{{ $vmsCount }}</h2>
                        <div class="text-muted text-uppercase fw-bold nm-stat-label">Akun VMess</div>
                    </div>
                    <div class="bg-primary-subtle rounded-3 nm-stat-icon text-primary flex-shrink-0">
                        <i class="fas fa-satellite-dish"></i>
                    </div>
                </div>
            </div>
        </div>
    </div>

    <!-- Card 2: VLESS -->
    <div class="col-6 col-lg-2">
        <div class="card border-0 shadow-sm h-100 overflow-hidden lift-hover">
            <div class="card-body p-3 p-md-4">
                <div class="d-flex justify-content-between align-items-center gap-2">
                    <div class="min-w-0">
                        <h2 class="fw-bold text-body mb-0 nm-stat-number">{{ $vlsCount }}</h2>
                        <div class="text-muted text-uppercase fw-bold nm-stat-label">Akun VLESS</div>
                    </div>
                    <div class="bg-warning-subtle rounded-3 nm-stat-icon text-warning-emphasis flex-shrink-0">
                        <i class="fas fa-shield-alt"></i>
                    </div>
                </div>
            </div>
        </div>
    </div>

    <!-- Card 3: Trojan -->
    <div class="col-6 col-lg-2">
        <div class="card border-0 shadow-sm h-100 overflow-hidden lift-hover">
            <div class="card-body p-3 p-md-4">
                <div class="d-flex justify-content-between align-items-center gap-2">
                    <div class="min-w-0">
                        <h2 class="fw-bold text-body mb-0 nm-stat-number">{{ $trjCount }}</h2>
                        <div class="text-muted text-uppercase fw-bold nm-stat-label">Akun Trojan</div>
                    </div>
                    <div class="bg-success-subtle rounded-3 nm-stat-icon text-success flex-shrink-0">
                        <i class="fas fa-horse"></i>
                    </div>
                </div>
            </div>
        </div>
    </div>

    <!-- Card 4: SSH -->
    <div class="col-6 col-lg-2">
        <div class="card border-0 shadow-sm h-100 overflow-hidden lift-hover">
            <div class="card-body p-3 p-md-4">
                <div class="d-flex justify-content-between align-items-center gap-2">
                    <div class="min-w-0">
                        <h2 class="fw-bold text-body mb-0 nm-stat-number">{{ $sshCount }}</h2>
                        <div class="text-muted text-uppercase fw-bold nm-stat-label">Akun SSH</div>
                    </div>
                    <div class="bg-info-subtle rounded-3 nm-stat-icon text-info-emphasis flex-shrink-0">
                        <i class="fas fa-terminal"></i>
                    </div>
                </div>
            </div>
        </div>
    </div>

    <!-- Card 5: ZVPN -->
    <div class="col-6 col-lg-2">
        <a href="{{ route('vpn.index', 'zvpn') }}" class="card border-0 shadow-sm h-100 overflow-hidden lift-hover text-decoration-none">
            <div class="card-body p-3 p-md-4">
                <div class="d-flex justify-content-between align-items-center gap-2">
                    <div class="min-w-0">
                        <h2 class="fw-bold text-body mb-0 nm-stat-number">{{ $zvpnCount ?? 0 }}</h2>
                        <div class="text-muted text-uppercase fw-bold nm-stat-label">Akun ZVPN</div>
                    </div>
                    <div class="bg-danger-subtle rounded-3 nm-stat-icon text-danger flex-shrink-0">
                        <i class="fas fa-bolt"></i>
                    </div>
                </div>
            </div>
        </a>
    </div>

    <!-- Card 6: OpenVPN -->
    <div class="col-6 col-lg-2">
        <a href="{{ route('services.index') }}" class="card border-0 shadow-sm h-100 overflow-hidden lift-hover text-decoration-none">
            <div class="card-body p-3 p-md-4">
                <div class="d-flex justify-content-between align-items-center gap-2">
                    <div class="min-w-0">
                        <h2 class="fw-bold text-body mb-0 nm-stat-number">{{ $ovpnCount ?? 0 }}</h2>
                        <div class="text-muted text-uppercase fw-bold nm-stat-label">Akun OpenVPN</div>
                    </div>
                    <div class="bg-secondary-subtle rounded-3 nm-stat-icon text-secondary flex-shrink-0">
                        <i class="fas fa-key"></i>
                    </div>
                </div>
            </div>
        </a>
    </div>
</div>

<div class="row g-4 mb-5">
    <div class="col-lg-12">
        <h4 class="fw-bold mb-3 nm-section-heading"><i class="fas fa-cogs text-primary me-2"></i> Manajemen Layanan</h4>
        <div class="d-flex flex-wrap align-items-center justify-content-between gap-2 mb-3 p-2 px-3 rounded-3 border bg-body-tertiary">
            <div class="small fw-semibold text-body">
                <i class="fas fa-route text-primary me-1"></i> Transport Aktif: WS · HTTPUpgrade · gRPC · XHTTP
            </div>
            <div class="d-flex gap-1">
                <a href="{{ route('services.index') }}" class="btn btn-sm btn-outline-primary"><i class="fas fa-layer-group me-1"></i> Layanan Sistem</a>
                <a href="/status" target="_blank" rel="noopener" class="btn btn-sm btn-outline-secondary"><i class="fas fa-chart-line me-1"></i> Server Status</a>
            </div>
        </div>
        <div class="row g-2 g-md-3">
            <div class="col-6 col-md-3">
                <a href="{{ route('vpn.create', 'vmess') }}" class="card border-0 shadow-sm text-center text-decoration-none h-100 lift-hover nm-action-card">
                    <div class="card-body py-3 px-2 py-md-4 px-md-3">
                        <div class="bg-primary-subtle rounded-circle d-inline-flex p-2 p-md-3 mb-2 mb-md-3 text-primary">
                            <i class="fas fa-plus-circle fa-2x"></i>
                        </div>
                        <div class="fw-bold">Buat Akun</div>
                        <div class="small text-muted">Vmess / Vless / Trojan</div>
                    </div>
                </a>
            </div>
            <div class="col-6 col-md-3">
                <a href="{{ route('vpn.master') }}" class="card border-0 shadow-sm text-center text-decoration-none h-100 lift-hover nm-action-card">
                    <div class="card-body py-3 px-2 py-md-4 px-md-3">
                        <div class="bg-warning-subtle rounded-circle d-inline-flex p-2 p-md-3 mb-2 mb-md-3 text-warning-emphasis">
                            <i class="fas fa-list fa-2x"></i>
                        </div>
                        <div class="fw-bold">Daftar Akun</div>
                        <div class="small text-muted">Lihat semua akun</div>
                    </div>
                </a>
            </div>
            <div class="col-6 col-md-3">
                <a href="{{ route('vpn.index', 'ssh') }}" class="card border-0 shadow-sm text-center text-decoration-none h-100 lift-hover nm-action-card">
                    <div class="card-body py-3 px-2 py-md-4 px-md-3">
                        <div class="bg-success-subtle rounded-circle d-inline-flex p-2 p-md-3 mb-2 mb-md-3 text-success">
                            <i class="fas fa-sync-alt fa-2x"></i>
                        </div>
                        <div class="fw-bold">Perpanjang</div>
                        <div class="small text-muted">Tambah masa aktif</div>
                    </div>
                </a>
            </div>
            <div class="col-6 col-md-3">
                <a href="/diag" class="card border-0 shadow-sm text-center text-decoration-none h-100 lift-hover nm-action-card">
                    <div class="card-body py-3 px-2 py-md-4 px-md-3">
                        <div class="bg-info-subtle rounded-circle d-inline-flex p-2 p-md-3 mb-2 mb-md-3 text-info-emphasis">
                            <i class="fas fa-chart-bar fa-2x"></i>
                        </div>
                        <div class="fw-bold">Statistik</div>
                        <div class="small text-muted">Diagnostik &amp; status sistem</div>
                    </div>
                </a>
            </div>
        </div>
    </div>
</div>

<script>
    function handleQuickLinkClick(e) {
        e.preventDefault();
        const sidebar = document.getElementById('sidebar');
        const overlay = document.getElementById('sidebarOverlay');
        
        if (window.innerWidth < 968) {
            // Mobile: Tampilkan sidebar
            if (sidebar && overlay) {
                sidebar.classList.add('active');
                overlay.classList.add('active');
            }
        } else {
            // PC/Desktop: Highlight menu sidebar
            if (sidebar) {
                // Hapus class lama dan picu reflow untuk me-restart animasi
                sidebar.classList.remove('sidebar-highlight');
                void sidebar.offsetWidth; 
                sidebar.classList.add('sidebar-highlight');
                
                // Highlight header menu 'Kelola VPN'
                const menuHeaders = document.querySelectorAll('.menu-header');
                let vpnHeader = null;
                menuHeaders.forEach(el => {
                    if (el.textContent.trim().toLowerCase().includes('kelola vpn')) {
                        vpnHeader = el;
                    }
                });
                
                if (vpnHeader) {
                    vpnHeader.style.transition = 'color 0.3s ease';
                    vpnHeader.style.color = 'var(--accent-color)';
                    setTimeout(() => {
                        vpnHeader.style.color = '';
                    }, 3000);
                }
            }
        }
    }
</script>
@endsection
