@extends('layouts.app')

@push('styles')
<style>
    .services-table td:first-child,
    .services-table th:first-child {
        white-space: nowrap;
        min-width: 120px;
    }
</style>
@endpush

@section('content')
<div class="container-fluid py-2">
    <div class="d-flex flex-wrap align-items-center justify-content-between gap-2 mb-3">
        <div>
            <h4 class="fw-bold mb-1"><i class="fas fa-layer-group text-primary me-2"></i> Layanan Sistem</h4>
            <div class="text-muted small">Status dan kontrol ZVPN, OpenVPN, dan SlowDNS dari panel.</div>
        </div>
        <a href="/status" target="_blank" rel="noopener" class="btn btn-sm btn-outline-primary me-1"><i class="fas fa-chart-line me-1"></i> Server Status</a>
        <a href="{{ route('services.index') }}" class="btn btn-sm btn-outline-secondary"><i class="fas fa-rotate me-1"></i> Muat ulang</a>
    </div>

    @if(session('success'))
        <div class="alert alert-success">{{ session('success') }}</div>
    @endif
    @if(session('error'))
        <div class="alert alert-danger">{{ session('error') }}</div>
    @endif

    @php
        $badge = function ($state) {
            return in_array($state, ['active'], true)
                ? '<span class="badge bg-success">aktif</span>'
                : '<span class="badge bg-secondary">' . e($state ?: 'inactive') . '</span>';
        };
        $on = function ($v) { return in_array(strtolower((string) $v), ['y', '1', 'true', 'yes'], true); };
        $actBtn = function ($name, $action, $label, $cls) {
            return '<form action="' . route('services.action', $name) . '" method="POST" class="d-inline">'
                . csrf_field()
                . '<input type="hidden" name="action" value="' . $action . '">'
                . '<button type="submit" class="btn btn-sm ' . $cls . '">' . $label . '</button>'
                . '</form>';
        };
    @endphp

    <div class="row g-3">
        {{-- Core Tunnel --}}
        <div class="col-12 col-lg-6">
            <div class="card h-100">
                <div class="card-body">
                    <div class="d-flex align-items-center justify-content-between mb-2">
                        <h5 class="fw-bold mb-0"><i class="fas fa-network-wired text-primary me-2"></i> Core Tunnel</h5>
                        {!! $badge($info['xray_status'] ?? 'inactive') !!}
                    </div>
                    <table class="table table-sm mb-3 services-table">
                        <tr><td class="text-muted">Xray Core</td><td>10001–10012 {!! $badge($info['xray_status'] ?? 'inactive') !!}</td></tr>
                        <tr><td class="text-muted">Dropbear</td><td>143 (internal WS) {!! $badge($info['dropbear_status'] ?? 'inactive') !!}</td></tr>
                        <tr><td class="text-muted">Squid Proxy</td><td>3128, 8000 {!! $badge($info['squid_status'] ?? 'inactive') !!}</td></tr>
                        <tr><td class="text-muted">BadVPN udpgw</td><td>7100, 7200, 7300 {!! $badge($info['udpgw_status'] ?? 'inactive') !!}</td></tr>
                        <tr><td class="text-muted">dnsdist</td><td>53 {!! $badge($info['dnsdist_status'] ?? 'inactive') !!}</td></tr>
                    </table>
                    <div class="d-flex gap-2 flex-wrap">
                        {!! $actBtn('xray', 'restart', 'Restart Xray', 'btn-outline-primary') !!}
                        {!! $actBtn('dropbear', 'restart', 'Restart Dropbear', 'btn-outline-primary') !!}
                    </div>
                </div>
            </div>
        </div>

        {{-- ZVPN --}}
        <div class="col-12 col-lg-4">
            <div class="card h-100">
                <div class="card-body">
                    <div class="d-flex align-items-center justify-content-between mb-2">
                        <h5 class="fw-bold mb-0"><i class="fas fa-bolt text-warning me-2"></i> ZVPN</h5>
                        {!! $badge($info['zivpn_status'] ?? 'inactive') !!}
                    </div>
                    <table class="table table-sm mb-3 services-table">
                        <tr><td class="text-muted">Diaktifkan</td><td>{{ $on($info['zivpn_enabled'] ?? 'n') ? 'Ya' : 'Tidak' }}</td></tr>
                        <tr><td class="text-muted">Binary</td><td>{{ $on($info['zivpn_installed'] ?? 'n') ? 'Terpasang' : 'Belum ada' }}</td></tr>
                        <tr><td class="text-muted">Port</td><td>{{ $info['zivpn_port'] ?? '-' }}</td></tr>
                    </table>
                    <div class="d-flex gap-2 flex-wrap">
                        {!! $actBtn('zivpn', 'start', 'Start', 'btn-outline-success') !!}
                        {!! $actBtn('zivpn', 'restart', 'Restart', 'btn-outline-primary') !!}
                        {!! $actBtn('zivpn', 'stop', 'Stop', 'btn-outline-danger') !!}
                    </div>
                </div>
            </div>
        </div>

        {{-- OpenVPN --}}
        <div class="col-12 col-lg-4">
            <div class="card h-100">
                <div class="card-body">
                    <div class="d-flex align-items-center justify-content-between mb-2">
                        <h5 class="fw-bold mb-0"><i class="fas fa-lock text-success me-2"></i> OpenVPN</h5>
                        {!! $badge($info['ovpn_status_' . trim(explode(' ', $info['ovpn_ports'] ?? '1194')[0])] ?? 'inactive') !!}
                    </div>
                    <table class="table table-sm mb-3 services-table">
                        <tr><td class="text-muted">Diaktifkan</td><td>{{ $on($info['ovpn_enabled'] ?? 'n') ? 'Ya' : 'Tidak' }}</td></tr>
                        <tr><td class="text-muted">Binary</td><td>{{ $on($info['ovpn_installed'] ?? 'n') ? 'Terpasang' : 'Belum ada' }}</td></tr>
                        <tr><td class="text-muted">Port</td><td>{{ trim($info['ovpn_ports'] ?? '-') ?: '-' }}</td></tr>
                        <tr><td class="text-muted">Client .crt</td><td>{{ $info['ovpn_clients'] ?? '0' }}</td></tr>
                        @foreach(explode(' ', trim($info['ovpn_ports'] ?? '')) as $p)
                            @if($p !== '')
                                <tr><td class="text-muted">Port {{ $p }}</td><td>{!! $badge($info['ovpn_status_' . $p] ?? 'inactive') !!}</td></tr>
                            @endif
                        @endforeach
                    </table>
                    <div class="d-flex gap-2 flex-wrap">
                        {!! $actBtn('ovpn', 'start', 'Start', 'btn-outline-success') !!}
                        {!! $actBtn('ovpn', 'restart', 'Restart', 'btn-outline-primary') !!}
                        {!! $actBtn('ovpn', 'stop', 'Stop', 'btn-outline-danger') !!}
                    </div>
                </div>
            </div>
        </div>

        {{-- SlowDNS --}}
        <div class="col-12 col-lg-4">
            <div class="card h-100">
                <div class="card-body">
                    <div class="d-flex align-items-center justify-content-between mb-2">
                        <h5 class="fw-bold mb-0"><i class="fas fa-globe text-info me-2"></i> SlowDNS</h5>
                        {!! $badge($info['slowdns_status_dnstt'] ?? 'inactive') !!}
                    </div>
                    <table class="table table-sm mb-3 services-table">
                        <tr><td class="text-muted">Diaktifkan</td><td>{{ $on($info['slowdns_enabled'] ?? 'n') ? 'Ya' : 'Tidak' }}</td></tr>
                        <tr><td class="text-muted">NS dnstt</td><td class="text-break">{{ $info['slowdns_ns'] ?? '-' }}</td></tr>
                        <tr><td class="text-muted">NS HC</td><td class="text-break">{{ $info['slowdns_ns2'] ?? '-' }}</td></tr>
                        <tr><td class="text-muted">PubKey</td><td class="text-break"><code>{{ $info['slowdns_pub'] ?? '-' }}</code></td></tr>
                        <tr><td class="text-muted">Port dnstt</td><td>{{ $info['slowdns_port_dnstt'] ?? '-' }} {!! $badge($info['slowdns_status_dnstt'] ?? 'inactive') !!}</td></tr>
                        <tr><td class="text-muted">Port HC</td><td>{{ $info['slowdns_port_hc'] ?? '-' }} {!! $badge($info['slowdns_status_hc'] ?? 'inactive') !!}</td></tr>
                        <tr><td class="text-muted">dnsdist :53</td><td>{!! $badge($info['dnsdist_status'] ?? 'inactive') !!}</td></tr>
                        <tr><td class="text-muted">Upstream</td><td><code>{{ $info['slowdns_upstream'] ?? '127.0.0.1:22' }}</code></td></tr>
                        <tr><td class="text-muted">DNS Resolver</td><td><code>1.1.1.1</code> / <code>8.8.8.8</code></td></tr>
                        <tr><td class="text-muted">Record type</td><td>HTTPS / TXT (Tomato), FT (HTTP Custom)</td></tr>
                    </table>
                    <div class="d-flex gap-2 flex-wrap">
                        <span class="small text-muted w-100">dnstt (Tomato / TXT):</span>
                        {!! $actBtn('dnstt', 'start', 'Start', 'btn-outline-success') !!}
                        {!! $actBtn('dnstt', 'restart', 'Restart', 'btn-outline-primary') !!}
                        {!! $actBtn('dnstt', 'stop', 'Stop', 'btn-outline-danger') !!}
                        <span class="small text-muted w-100 mt-2">HTTP Custom (FT):</span>
                        {!! $actBtn('hc', 'start', 'Start', 'btn-outline-success') !!}
                        {!! $actBtn('hc', 'restart', 'Restart', 'btn-outline-primary') !!}
                        {!! $actBtn('hc', 'stop', 'Stop', 'btn-outline-danger') !!}
                        <span class="small text-muted w-100 mt-2">dnsdist (Port 53):</span>
                        {!! $actBtn('dnsdist', 'start', 'Start', 'btn-outline-success') !!}
                        {!! $actBtn('dnsdist', 'restart', 'Restart', 'btn-outline-primary') !!}
                        {!! $actBtn('dnsdist', 'stop', 'Stop', 'btn-outline-danger') !!}
                    </div>
                </div>
            </div>
        </div>
    </div>

    {{-- Download config OpenVPN per akun --}}
    <div class="card mt-3">
        <div class="card-body">
            <h5 class="fw-bold mb-3"><i class="fas fa-download text-primary me-2"></i> Config OpenVPN per Akun</h5>
            <p class="text-muted small mb-3">Masukkan username akun (dari daftar akun) untuk mengunduh file <code>.ovpn</code> yang siap diimpor ke client.</p>
            <form action="{{ route('services.index') }}" method="GET" class="row g-2 align-items-end" onsubmit="event.preventDefault(); const u = this.querySelector('input').value.trim(); if (u) window.location = '{{ url('/services/ovpn') }}/' + encodeURIComponent(u);">
                <div class="col-12 col-md-6">
                    <label class="form-label small text-muted mb-1">Username akun</label>
                    <input type="text" class="form-control" placeholder="mis. netmedia" required>
                </div>
                <div class="col-12 col-md-auto">
                    <button type="submit" class="btn btn-primary"><i class="fas fa-file-arrow-down me-1"></i> Unduh .ovpn</button>
                </div>
            </form>
        </div>
    </div>
</div>
@endsection
