<?php

namespace App\Http\Controllers;

use App\Services\VpnService;
use Illuminate\Http\Request;

class ServicesController extends Controller
{
    protected $vpn;

    // Service name (from the bridge) => label shown in the UI
    protected $allowed = [
        'xray'     => 'Xray Core',
        'dropbear' => 'Dropbear (SSH-WS)',
        'udpgw'    => 'BadVPN udpgw',
        'squid'    => 'Squid Proxy',
        'ovpn'     => 'OpenVPN',
        'zivpn'    => 'ZIVPN (UDP)',
        'dnstt'    => 'SlowDNS (dnstt)',
        'hc'       => 'SlowDNS (HTTP Custom)',
        'dnsdist'  => 'dnsdist (Port 53)',
    ];

    public function __construct(VpnService $vpn)
    {
        $this->vpn = $vpn;
    }

    public function index()
    {
        $raw = trim($this->vpn->executeBash('netmedia-db services')['output']);
        $info = [];
        foreach (explode("\n", $raw) as $line) {
            if (strpos($line, '=') === false) {
                continue;
            }
            [$k, $v] = explode('=', $line, 2);
            $info[trim($k)] = trim($v);
        }

        return view('services.index', [
            'info'    => $info,
            'allowed' => $this->allowed,
        ]);
    }

    public function action(Request $request, $name)
    {
        $request->validate([
            'action' => 'required|in:start,stop,restart',
        ]);

        if (!isset($this->allowed[$name])) {
            abort(404);
        }

        $res = $this->vpn->executeBash(
            'netmedia-db service-action ' . escapeshellarg($name) . ' ' . escapeshellarg($request->input('action'))
        );

        $ok = !empty($res['success']);
        return redirect()->route('services.index')
            ->with($ok ? 'success' : 'error', $ok
                ? "Aksi {$request->input('action')} untuk {$this->allowed[$name]} dikirim."
                : "Gagal: " . ($res['error'] ?: $res['output']));
    }

    public function ovpnClient($user)
    {
        // Only hand out configs for accounts that really exist in our db
        $info = $this->vpn->executeBash('netmedia-db info ' . escapeshellarg($user));
        if (empty(trim($info['output']))) {
            abort(404);
        }

        $res = $this->vpn->executeBash('netmedia-db ovpn-client ' . escapeshellarg($user));
        if (empty($res['success'])) {
            abort(500, 'Gagal membuat config OpenVPN');
        }

        return response($res['output'], 200, [
            'Content-Type'        => 'application/x-openvpn-profile',
            'Content-Disposition' => 'attachment; filename="' . $user . '.ovpn"',
        ]);
    }
}
