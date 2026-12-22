<?php

namespace App\Http\Controllers;

use Illuminate\Http\Request;
use App\Services\VpnService;

class DashboardController extends Controller
{
    public function index(VpnService $vpn)
    {
        $authUser = auth()->user();

        if ($authUser->role === 'customer') {
            $sshCount = \App\Models\VpnAccount::where('user_id', $authUser->id)->where('service', 'ssh')->count();
            $vmsCount = \App\Models\VpnAccount::where('user_id', $authUser->id)->where('service', 'vmess')->count();
            $vlsCount = \App\Models\VpnAccount::where('user_id', $authUser->id)->where('service', 'vless')->count();
            $trjCount = \App\Models\VpnAccount::where('user_id', $authUser->id)->where('service', 'trojan')->count();
            $ssnCount = \App\Models\VpnAccount::where('user_id', $authUser->id)->where('service', 'shadowsocks')->count();
        } else {
            // Sumber kebenaran: users.db panel via bridge netmedia-db
            $counts = ['ssh' => 0, 'vless' => 0, 'vmess' => 0, 'trojan' => 0, 'shadowsocks' => 0, 'ovpn' => 0, 'zvpn' => 0];
            $res = $vpn->executeBash('netmedia-db counts');
            $parsed = json_decode(trim((string) ($res['output'] ?? '')), true);
            if (is_array($parsed)) {
                foreach ($counts as $proto => $_v) {
                    if (isset($parsed[$proto])) $counts[$proto] = (int) $parsed[$proto];
                }
            }
            $sshCount = (int) $vpn->count("awk -F: '\$3>=1000 && \$1!=\"nobody\" {c++} END{print c+0}' /etc/passwd 2>/dev/null");
            $vmsCount = $counts['vmess'];
            $vlsCount = $counts['vless'];
            $trjCount = $counts['trojan'];
            $ssnCount = $counts['shadowsocks'];
            $zvpnCount = $counts['zvpn'];
            $ovpnCount = $counts['ovpn'];
        }

        return view('dashboard', compact('sshCount', 'vmsCount', 'vlsCount', 'trjCount', 'ssnCount', 'zvpnCount', 'ovpnCount'));
    }
}
