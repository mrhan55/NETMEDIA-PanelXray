<?php

namespace App\Http\Controllers;

use Illuminate\Http\Request;
use App\Services\VpnService;
use Illuminate\Support\Facades\Log;

class VpnController extends Controller
{
    protected $vpn;
    protected $protocols = ['ssh', 'vmess', 'vless', 'trojan', 'zvpn'];

    public function __construct(VpnService $vpn)
    {
        $this->vpn = $vpn;
        // Shadowsocks hanya tampil bila diaktifkan di config/protocols.php
        if (config('protocols.shadowsocks')) {
            $this->protocols = ['ssh', 'vmess', 'vless', 'trojan', 'zvpn', 'shadowsocks'];
        }
    }

    public function index($protocol)
    {
        if (!in_array($protocol, $this->protocols)) {
            abort(404);
        }

        $parsedUsers = $this->vpn->getAccounts($protocol);
        
        $authUser = auth()->user();
        if ($authUser->role === 'customer') {
            $ownedVpnUsernames = \App\Models\VpnAccount::where('user_id', $authUser->id)
                ->where('service', $protocol)
                ->pluck('vpn_username')
                ->map(fn($name) => strtolower($name))
                ->toArray();
                
            $parsedUsers = array_filter($parsedUsers, function($user) use ($ownedVpnUsernames) {
                return in_array(strtolower($user['username']), $ownedVpnUsernames);
            });
        } else {
            // Admin: get all owners for mapping
            $vpnAccounts = \App\Models\VpnAccount::with('user')->where('service', $protocol)->get()->keyBy(function($item) {
                return strtolower($item->vpn_username);
            });
            
            foreach ($parsedUsers as &$user) {
                $lowerUser = strtolower($user['username']);
                if (isset($vpnAccounts[$lowerUser]) && $vpnAccounts[$lowerUser]->user) {
                    $u = $vpnAccounts[$lowerUser]->user;
                    $user['creator_name'] = $u->username ?? $u->name;
                } else {
                    $user['creator_name'] = 'Sistem';
                }
            }
        }
        
        $basePrice = \App\Models\Price::where('protocol', $protocol)->value('price') ?? 0;
        $ipPrice = \App\Models\Price::where('protocol', 'add_ip')->value('price') ?? 0;
        $maxIpLimit = (int) (\App\Models\Setting::where('key', 'max_ip_limit')->value('value') ?? 0);
        
        // Tambahkan akun yang berstatus pending pembayaran (QRIS)
        $pendingQuery = \App\Models\Transaction::whereIn('type', ['vpn_purchase_qris', 'vpn_renew_qris'])
            ->where('status', 'pending');
            
        if ($authUser->role === 'customer') {
            $pendingQuery->where('user_id', $authUser->id);
        }
        
        $pendingTxs = $pendingQuery->get();
        foreach ($pendingTxs as $tx) {
            try {
                $meta = is_string($tx->metadata) ? json_decode($tx->metadata, true) : $tx->metadata;
                if (isset($meta['protocol']) && $meta['protocol'] === $protocol) {
                    // Check if expired
                    if ($tx->created_at->addMinutes(5)->isPast()) {
                        $tx->status = 'cancelled';
                        $tx->save();
                        continue;
                    }
                    
                    $parsedUsers[] = [
                        'username' => $meta['username'] ?? 'unknown',
                        'created_at' => $tx->created_at->format('Y-m-d'),
                        'expires_at' => \Carbon\Carbon::now()->addDays((int)($meta['days'] ?? 0))->format('Y-m-d'),
                        'ip_limit' => (int)($meta['limit_ip'] ?? 1),
                        'quota' => (int)($meta['quota'] ?? 0),
                        'status' => 'Menunggu Pembayaran',
                        'is_pending_payment' => true,
                        'active' => 0,
                        'transaction_id' => $tx->id,
                        'creator_name' => $authUser->role === 'admin' ? ($tx->user?->username ?? $tx->user?->name ?? 'Unknown') : 'Anda'
                    ];
                }
            } catch (\Throwable $e) {
                \Illuminate\Support\Facades\Log::error('Error processing pending transaction: ' . $e->getMessage());
            }
        }
        
        return view('vpn.list', compact('protocol', 'parsedUsers', 'basePrice', 'ipPrice', 'maxIpLimit'));
    }

    public function master()
    {
        $parsedUsers = $this->vpn->getAccounts(null); // Fetch all
        $bugs = $this->vpn->bugList();
        return view('vpn.master', compact('parsedUsers', 'bugs'));
    }

    public function viewConfig($protocol, $username)
    {
        if (!in_array($protocol, $this->protocols)) {
            return response()->json(['error' => 'Invalid protocol'], 400);
        }

        $authUser = auth()->user();
        if ($authUser->role === 'customer') {
            $owns = \App\Models\VpnAccount::where('user_id', $authUser->id)
                ->where('service', $protocol)
                ->where('vpn_username', $username)
                ->exists();
            if (!$owns) {
                return response()->json(['error' => 'Unauthorized action.'], 403);
            }
        }

        $configText = $this->vpn->getAccountConfig($protocol, $username);
        if (is_array($configText)) {
            $configText['bugs'] = $this->vpn->bugList();
        }
        return response()->json(['config' => $configText]);
    }

    public function create($protocol)
    {
        if (!in_array($protocol, $this->protocols)) {
            abort(404);
        }

        $basePrice = \App\Models\Price::where('protocol', $protocol)->value('price') ?? 0;
        $ipPrice = \App\Models\Price::where('protocol', 'add_ip')->value('price') ?? 0;
        $maxIpLimit = (int) (\App\Models\Setting::where('key', 'max_ip_limit')->value('value') ?? 0);
        $bugs = $this->vpn->bugList();

        return view('vpn.create', compact('protocol', 'basePrice', 'ipPrice', 'maxIpLimit', 'bugs'));
    }

    /**
     * Helper: Execute a Python script on the VPS via base64 piping.
     * Delegates to VpnService::runPython for a flat, non-nested execution.
     */
    private function runPython($script)
    {
        return $this->vpn->runPython($script);
    }

    /**
     * Helper: Pipe input lines into a shell command on the VPS.
     * Uses the bridge's native stdin support — no base64 nesting needed.
     */
    private function pipeInputToCommand($lines, $command)
    {
        $stdinData = implode("\n", $lines) . "\n";
        return $this->vpn->executeBashWithStdin($command, $stdinData);
    }

    public function store(Request $request, $protocol)
    {
        if (!in_array($protocol, $this->protocols)) {
            abort(404);
        }

        // NETMEDIA: username harus kompatibel users.db + useradd Linux -> ^[a-z_][a-z0-9_-]{0,31}$
        $validated = $request->validate([
            'username' => 'required|string|max:32|regex:/^[a-z_][a-z0-9_-]{0,31}$/',
            'password' => 'nullable|string|max:30',
            'limit_ip' => 'nullable|integer|min:0',
            'expired' => 'required|integer|min:0|max:365',
            'sni_config' => 'nullable|string|max:64',
            'quota' => 'nullable|integer|min:0',
            'protos' => 'nullable|array',
            'protos.*' => 'in:ssh,ovpn,zvpn,vless,vmess,trojan',
            'payment_method' => 'nullable|string|in:saldo,qris,trial'
        ]);

        $userStr = $validated['username'];
        $exp = $validated['expired'];
        $pw = $validated['password'] ?? '1';
        $ip = (int) ($validated['limit_ip'] ?? 1);
        $sni = $validated['sni_config'] ?? '3';
        $quota = $validated['quota'] ?? '0';
        $paymentMethod = $validated['payment_method'] ?? 'saldo';
        // Protokol tambahan (opsional): 1 akun bisa akses SSH + OpenVPN + ZIVPN + Xray sekaligus.
        $protosExtra = array_values(array_unique(array_filter((array) ($validated['protos'] ?? []))));
        
        $isTrial = $paymentMethod === 'trial';
        if ($isTrial) {
            $exp = 1; // Untuk backend Xray/SSH, kita paksa 1 hari karena tidak mendukung menit.
        }

        $authUser = auth()->user();

        // Lifetime (0 hari) hanya boleh dibuat Admin
        if ($exp == 0 && $authUser->role !== 'admin') {
            return back()->with('sweet_error', 'Lifetime (Tanpa Batas) hanya dapat dibuat oleh Admin.')->withInput();
        }

        $maxIpLimit = (int) (\App\Models\Setting::where('key', 'max_ip_limit')->value('value') ?? 0);
        if ($authUser->role === 'customer' && $maxIpLimit > 0 && $ip > $maxIpLimit) {
            return back()->with('sweet_error', "Limit IP maksimal untuk customer adalah {$maxIpLimit}. Silakan turunkan limit IP.")->withInput();
        }

        // Harga dan Validasi Saldo (Khusus Customer)
        $totalPrice = 0;
        if ($authUser->role === 'customer') {
            $activeCount = \App\Models\VpnAccount::where('user_id', $authUser->id)->count();
            if ($activeCount >= $authUser->vpn_account_limit) {
                return back()->with('sweet_error', "Gagal membuat akun: Anda telah mencapai batas maksimal pembuatan akun VPN ({$authUser->vpn_account_limit} akun aktif).")->withInput();
            }
            
            // Hitung harga
            $basePriceObj = \App\Models\Price::where('protocol', $protocol)->first();
            $basePrice = $basePriceObj->price ?? 0; // Default 0 jika belum diset
            $ipPriceObj = \App\Models\Price::where('protocol', 'add_ip')->first();
            $ipPrice = $ipPriceObj->price ?? 0;
            
            $vpnCost = round(($basePrice / 30) * $exp);
            $extraIpCost = $ip > 1 ? ($ipPrice * ($ip - 1)) : 0; // Misal harga extra IP flat per pembuatan
            
            $totalPrice = $vpnCost + $extraIpCost;

            // Jika trial, lewati pengecekan harga dan cek limit trial
            if ($isTrial) {
                $totalPrice = 0;
                $trialCount = \App\Models\VpnAccount::where('user_id', $authUser->id)
                    ->where('is_trial', true)
                    ->where('created_at', '>=', now()->subDays(7))
                    ->count();
                if ($trialCount >= 3) {
                    return back()->with('sweet_error', "Batas pembuatan akun Trial tercapai (3 kali per minggu).")->withInput();
                }
            } else {
                if ($totalPrice <= 0) {
                    return back()->with('sweet_error', "Gagal membuat akun: Layanan ini belum memiliki harga. Silakan hubungi Admin.")->withInput();
                }

                if ($paymentMethod === 'saldo' && $authUser->balance < $totalPrice) {
                    return back()->with('sweet_error', "Saldo tidak mencukupi. Total tagihan Rp " . number_format($totalPrice, 0, ',', '.') . ", sedangkan saldo Anda Rp " . number_format($authUser->balance, 0, ',', '.'))->withInput();
                }
            }
        }

        // Pre-flight check: satu sumber kebenaran = /etc/netmedia-panel/users.db
        $resCheck = $this->vpn->executeBash('netmedia-db info ' . escapeshellarg($userStr));
        if (!empty(trim((string) ($resCheck['output'] ?? '')))) {
            return back()->with('sweet_error', "Gagal membuat akun: Username '$userStr' sudah terdaftar di panel!")->withInput();
        }
        if ($protocol === 'ssh') {
            $resOs = $this->vpn->executeBash('id -u ' . escapeshellarg($userStr) . ' >/dev/null 2>&1 && echo 1 || echo 0');
            if (intval(trim((string) ($resOs['output'] ?? '0'))) === 1) {
                return back()->with('sweet_error', "Gagal membuat akun: Username '$userStr' sudah terdaftar di sistem SSH!")->withInput();
            }
        }

        if ($authUser->role === 'customer' && $paymentMethod === 'qris' && $totalPrice > 0) {
            $uniqueCode = rand(1, 100);
            $finalTotal = $totalPrice + $uniqueCode;
            
            $trx = \App\Models\Transaction::create([
                'reference' => 'VPN-' . strtoupper(\Illuminate\Support\Str::random(10)),
                'user_id' => $authUser->id,
                'type' => 'vpn_purchase_qris',
                'amount' => $totalPrice,
                'unique_code' => $uniqueCode,
                'total_amount' => $finalTotal,
                'status' => 'pending',
                'description' => "Pembelian VPN $protocol ($userStr) $exp Hari",
                'metadata' => [
                    'protocol' => $protocol,
                    'username' => $userStr,
                    'password' => $pw,
                    'days' => $exp,
                    'limit_ip' => $ip,
                    'sni_config' => $sni,
                    'quota' => $quota
                ]
            ]);

            return redirect()->route('checkout.show', $trx->id)->with('sweet_success', 'Pesanan dibuat. Silakan selesaikan pembayaran.');
        }

        $res = null;

        if ($protocol === 'ssh') {
            // SSH creation: shell WAJIB /bin/bash (nologin/false mematikan SSH-over-WS), home dibuat (-m).
            $safeUser = escapeshellarg($userStr);
            $safePw = escapeshellarg($pw);
            if ($exp == 0) {
                // Lifetime: tanpa expiry OS (chage -E -1) + epoch 0 di users.db.
                $this->vpn->executeBash(
                    "useradd -m -s /bin/bash {$safeUser} && printf '%s:%s\\n' {$safeUser} {$safePw} | chpasswd && chage -E -1 {$safeUser} >/dev/null 2>&1 || true"
                );
            } else {
                $later = date('Y-m-d', strtotime("+$exp days"));
                $this->vpn->executeBash(
                    "useradd -m -e {$later} -s /bin/bash {$safeUser} && printf '%s:%s\\n' {$safeUser} {$safePw} | chpasswd"
                );
            }
            $res = $this->vpn->executeBash('id -u ' . $safeUser . ' >/dev/null 2>&1 && echo 1');
            if ($res['success']) {
                $protosDb = implode(',', array_merge(['ssh'], $protosExtra));
                $this->vpn->executeBash('netmedia-db register ' . $safeUser . ' ' . (int) $exp . ' ' . escapeshellarg($protosDb) . ' ' . $safePw);
                if ($exp == 0) {
                    $this->vpn->executeBash('netmedia-db setexpiry ' . $safeUser . ' 0');
                }
                $this->vpn->executeBash('mkdir -p /etc/netmedia-panel/limit && echo ' . escapeshellarg((string) $ip) . ' > ' . escapeshellarg("/etc/netmedia-panel/limit/ssh_{$userStr}_ip"));
            }
        } elseif ($protocol === 'zvpn') {
            // ZVPN: identik akun SSH (username+password via PAM), registrasi ke users.db.
            $safeUser = escapeshellarg($userStr);
            $safePw = escapeshellarg($pw);
            $this->vpn->executeBash(
                'useradd -m -s /bin/bash ' . $safeUser . ' 2>/dev/null || true; printf \'%s:%s\n\' ' . $safeUser . ' ' . $safePw . ' | chpasswd'
            );
            if ($exp == 0) {
                $this->vpn->executeBash('chage -E -1 ' . $safeUser . ' 2>/dev/null || true');
            }
            $this->vpn->executeBash('netmedia-db register ' . $safeUser . ' ' . (int) $exp . ' zvpn ' . $safePw);
            if ($exp == 0) {
                $this->vpn->executeBash('netmedia-db setexpiry ' . $safeUser . ' 0');
            }
            if ($ip > 0) {
                $this->vpn->executeBash('mkdir -p /etc/netmedia-panel/limit && echo ' . escapeshellarg((string) $ip) . ' > ' . escapeshellarg("/etc/netmedia-panel/limit/zvpn_{$userStr}_ip"));
            }
            $res = ['success' => true, 'output' => '', 'error' => ''];
        } else {
            // Xray protocols: pipe input lines to the appropriate add script
            $scriptMap = [
                'vmess' => 'addws',
                'vless' => 'addvless',
                'trojan' => 'addtr',
                'shadowsocks' => 'addss'
            ];
            $cmd = $scriptMap[$protocol] ?? 'addws';

            // Input lines matching the non-interactive read order in the scripts:
            // 1. CFG_CHOICE (SNI config: 1/2/3)
            // 2. username
            // 3. masaaktif (expiry days)
            // 4. Quota (GB)
            // 5. iplimit
            $inputLines = [$sni, $userStr, $exp, $quota, $ip];

            Log::info("CREATE: Piping to $cmd with inputs: " . json_encode($inputLines));
            $res = $this->pipeInputToCommand($inputLines, $cmd);
            Log::info("CREATE result: code={$res['success']}, output=" . substr($res['output'], 0, 500));
        }

        if ($res && $res['success']) {
            if ($paymentMethod === 'saldo' && $totalPrice > 0 && !$isTrial) {
                $authUser->balance -= $totalPrice;
                $authUser->save();

                \App\Models\Transaction::create([
                    'reference' => 'VPN-' . strtoupper(\Illuminate\Support\Str::random(10)),
                    'user_id' => $authUser->id,
                    'type' => 'vpn_purchase',
                    'amount' => $totalPrice,
                    'total_amount' => $totalPrice,
                    'status' => 'success',
                    'description' => "Pembuatan VPN $protocol ($userStr) $exp Hari"
                ]);

                \App\Models\Notification::create([
                    'user_id' => $authUser->id,
                    'type' => 'order',
                    'message' => "Pembelian VPN $protocol ($userStr) berhasil. Saldo terpotong Rp " . number_format($totalPrice, 0, ',', '.'),
                ]);
            }

            // Register to SQLite database
            $tgId = auth()->user()->telegram_id ?? '0';
            $this->vpn->registerAccountToDb($tgId, $protocol, $userStr, $exp, $isTrial);
            
            // Catat kepemilikan di database Laravel
            \App\Models\VpnAccount::create([
                'user_id' => auth()->id(),
                'vpn_username' => $userStr,
                'service' => $protocol,
                'is_trial' => $isTrial
            ]);

            return redirect()->route('vpn.index', $protocol)->with('sweet_success', "Akun $userStr berhasil dibuat!" . ($isTrial ? ' (Trial 15 Menit)' : ''));
        }

        $debugError = $res['error'] ?? 'Unknown error';
        $debugOutput = $res['output'] ?? '';
        $fullMsg = 'Gagal membuat akun: ' . $debugError;
        if (!empty($debugOutput)) {
            $fullMsg .= "\nOutput Log:\n" . $debugOutput;
        }

        return back()->with('sweet_error', $fullMsg)->withInput();
    }

    public function renewForm($protocol, $user)
    {
        $authUser = auth()->user();
        if ($authUser->role === 'customer') {
            $owns = \App\Models\VpnAccount::where('user_id', $authUser->id)
                ->where('service', $protocol)
                ->where('vpn_username', $user)
                ->exists();
            if (!$owns) {
                abort(403, 'Unauthorized action.');
            }
        }

        $quota = 0;
        $limit_ip = 1;

        if ($protocol !== 'ssh' && $protocol !== 'zvpn') {
            // Fetch Quota
            $resQ = $this->vpn->executeBash("cat /etc/{$protocol}/{$user} 2>/dev/null");
            $qBytes = intval(trim($resQ['output']));
            if ($qBytes > 0) {
                $quota = floor($qBytes / (1024 * 1024 * 1024)); // Convert back to GB
            }
        }

        // Fetch IP Limit (SSH and Xray)
        $resIp = $this->vpn->executeBash("cat /etc/netmedia-panel/limit/{$protocol}_{$user}_ip 2>/dev/null || cat /etc/kyt/limit/{$protocol}/ip/{$user} 2>/dev/null");
        $lIp = intval(trim($resIp['output']));
        if ($lIp > 0) {
            $limit_ip = $lIp;
        } elseif ($lIp === 0 && trim($resIp['output']) === '0') {
            $limit_ip = 0;
        }

        $basePrice = \App\Models\Price::where('protocol', $protocol)->value('price') ?? 0;
        $ipPrice = \App\Models\Price::where('protocol', 'add_ip')->value('price') ?? 0;
        $maxIpLimit = (int) (\App\Models\Setting::where('key', 'max_ip_limit')->value('value') ?? 0);

        return view('vpn.renew', compact('protocol', 'user', 'quota', 'limit_ip', 'basePrice', 'ipPrice', 'maxIpLimit'));
    }

    public function renew(Request $request, $protocol, $user)
    {
        $authUser = auth()->user();
        
        $validated = $request->validate([
            'days' => 'required|integer|min:0|max:365',
            'quota' => 'nullable|integer|min:0',
            'limit_ip' => 'nullable|integer|min:0',
            'payment_method' => 'nullable|string|in:saldo,qris'
        ]);
        
        $days = (int) $validated['days'];
        $quota = (int) ($validated['quota'] ?? 0);
        $limit_ip = (int) ($validated['limit_ip'] ?? 1);
        $paymentMethod = $validated['payment_method'] ?? 'saldo';

        // Lifetime (0 hari) hanya boleh dilakukan Admin
        if ($days == 0 && $authUser->role !== 'admin') {
            return back()->with('sweet_error', 'Lifetime (Tanpa Batas) hanya dapat diatur oleh Admin.')->withInput();
        }

        $totalPrice = 0;

        if ($authUser->role === 'customer') {
            $owns = \App\Models\VpnAccount::where('user_id', $authUser->id)
                ->where('service', $protocol)
                ->where('vpn_username', $user)
                ->exists();
            if (!$owns) abort(403, 'Unauthorized action.');

            $maxIpLimit = (int) (\App\Models\Setting::where('key', 'max_ip_limit')->value('value') ?? 0);
            if ($maxIpLimit > 0 && $limit_ip > $maxIpLimit) {
                return back()->with('sweet_error', "Limit IP maksimal untuk customer adalah {$maxIpLimit}. Silakan turunkan limit IP.")->withInput();
            }

            // Hitung harga perpanjangan (durasi + addon IP)
            $basePrice = \App\Models\Price::where('protocol', $protocol)->value('price') ?? 0;
            $ipPrice = \App\Models\Price::where('protocol', 'add_ip')->value('price') ?? 0;
            $totalPrice = round(($basePrice / 30) * $days);
            $totalPrice += $limit_ip > 1 ? ($ipPrice * ($limit_ip - 1)) : 0;

            if ($totalPrice <= 0) {
                return back()->with('sweet_error', "Gagal perpanjang: Layanan ini belum memiliki harga. Silakan hubungi Admin.")->withInput();
            }

            if ($paymentMethod === 'saldo' && $authUser->balance < $totalPrice) {
                return back()->with('sweet_error', "Saldo tidak mencukupi untuk perpanjangan. Tagihan: Rp " . number_format($totalPrice, 0, ',', '.'))->withInput();
            }
        }

        if ($authUser->role === 'customer' && $paymentMethod === 'qris' && $totalPrice > 0) {
            $uniqueCode = rand(1, 100);
            $finalTotal = $totalPrice + $uniqueCode;
            
            $trx = \App\Models\Transaction::create([
                'reference' => 'VPNR-' . strtoupper(\Illuminate\Support\Str::random(10)),
                'user_id' => $authUser->id,
                'type' => 'vpn_renew_qris',
                'amount' => $totalPrice,
                'unique_code' => $uniqueCode,
                'total_amount' => $finalTotal,
                'status' => 'pending',
                'description' => "Perpanjangan VPN $protocol ($user) $days Hari",
                'metadata' => [
                    'protocol' => $protocol,
                    'username' => $user,
                    'days' => $days,
                    'limit_ip' => $limit_ip,
                    'quota' => $quota
                ]
            ]);

            return redirect()->route('checkout.show', $trx->id)->with('sweet_success', 'Pesanan perpanjangan dibuat. Silakan selesaikan pembayaran.');
        }

        if ($protocol === 'ssh') {
            if ($days == 0) {
                // Lifetime: hapus batas expiry OS + epoch 0 di users.db
                $safeUser = escapeshellarg((string) $user);
                $this->vpn->executeBash('chage -E -1 ' . $safeUser . ' 2>/dev/null || true');
                $this->vpn->executeBash('netmedia-db setexpiry ' . $safeUser . ' 0');
                $res = ['success' => true, 'expires_at' => 'never'];
            } else {
                $this->vpn->executeBash("netmedia-db renew " . escapeshellarg($user) . " " . $days);
                $res = $this->vpn->renewSshAccount($user, $days, $limit_ip);
            }
        } elseif ($protocol === 'zvpn') {
            // ZVPN: identik akun SSH (users.db), perpanjang lewat netmedia-db.
            $this->vpn->executeBash("netmedia-db renew " . escapeshellarg($user) . " " . $days);
            if ($days == 0) {
                $this->vpn->executeBash('netmedia-db setexpiry ' . escapeshellarg($user) . ' 0');
                $res = ['success' => true, 'expires_at' => 'never'];
            } else {
                $res = ['success' => true, 'expires_at' => date('Y-m-d', strtotime("+$days days"))];
            }
        } else {
            $res = $this->vpn->renewXrayAccount($protocol, $user, $days, $quota, $limit_ip);
        }

        if (!empty($res['success'])) {
            $newExpiry = $res['expires_at'] ?? null;
            if ($newExpiry && $newExpiry !== 'never') {
                $this->vpn->updateAccountExpiry($protocol, $user, $newExpiry);
            }

            // Reactivate/Unsuspend and convert to normal account if it was a trial
            $acc = \App\Models\VpnAccount::where('service', $protocol)->where('vpn_username', $user)->first();
            if ($acc && $acc->is_trial) {
                $safeUser = escapeshellarg((string) $user);
                if ($protocol === 'ssh') {
                    $this->vpn->executeBash("unsuspssh --user {$safeUser}");
                } else {
                    $scriptMap = ['vmess' => 'unsuspws', 'vless' => 'unsuspvless', 'trojan' => 'unsusptr', 'shadowsocks' => 'unsuspss'];
                    $cmd = $scriptMap[$protocol] ?? 'unsuspws';
                    $this->vpn->executeBash("{$cmd} --user {$safeUser}");
                }
                
                $dbScript = "import sqlite3; c=sqlite3.connect('/usr/bin/kyt/database.db'); c.execute(\"UPDATE account_registry SET active=1, is_trial=0 WHERE service='{$protocol}' AND username='{$user}'\"); c.commit()";
                $this->runPython($dbScript);

                $acc->is_trial = false;
                $acc->admin_suspended = false;
                $acc->save();
            }

            if ($authUser->role === 'customer' && $paymentMethod === 'saldo' && $totalPrice > 0) {
                $authUser->balance -= $totalPrice;
                $authUser->save();

                \App\Models\Transaction::create([
                    'reference' => 'VPNR-' . strtoupper(\Illuminate\Support\Str::random(10)),
                    'user_id' => $authUser->id,
                    'type' => 'vpn_renew',
                    'amount' => $totalPrice,
                    'total_amount' => $totalPrice,
                    'status' => 'success',
                    'description' => "Perpanjangan VPN $protocol ($user) $days Hari",
                ]);

                \App\Models\Notification::create([
                    'user_id' => $authUser->id,
                    'type' => 'order',
                    'message' => "Perpanjangan VPN $protocol ($user) berhasil. Saldo terpotong Rp " . number_format($totalPrice, 0, ',', '.'),
                ]);
            }

            return redirect()->route('vpn.index', $protocol)->with('sweet_success', "Akun $user berhasil diperpanjang.");
        }

        $errMsg = $res['error'] ?? 'Unknown error';
        return back()->with('sweet_error', 'Gagal perpanjang: ' . $errMsg);
    }

    public function suspend($protocol, $user)
    {
        $authUser = auth()->user();
        if ($authUser->role === 'customer') {
            $owns = \App\Models\VpnAccount::where('user_id', $authUser->id)
                ->where('service', $protocol)
                ->where('vpn_username', $user)
                ->exists();
            if (!$owns) abort(403, 'Unauthorized action.');
        }

        $safeUser = escapeshellarg((string) $user);
        if ($protocol === 'ssh') {
            $res = $this->vpn->executeBash("suspssh --user {$safeUser} --reason manual");
        } elseif ($protocol === 'zvpn') {
            $this->vpn->executeBash('netmedia-db suspend ' . $safeUser . ' manual >/dev/null 2>&1 || true');
            $res = $this->vpn->executeBash("suspssh --user {$safeUser} --reason manual");
        } else {
            $scriptMap = [
                'vmess' => 'suspws',
                'vless' => 'suspvless',
                'trojan' => 'susptr',
                'shadowsocks' => 'suspss'
            ];
            $cmd = $scriptMap[$protocol] ?? 'suspws';
            $this->vpn->executeBash('netmedia-db suspend ' . $safeUser . ' manual >/dev/null 2>&1 || true');
            $res = $this->vpn->executeBash("{$cmd} --user {$safeUser} --reason manual");
        }

        $dbInfo = $this->vpn->executeBash('netmedia-db info ' . $safeUser);
        Log::info("SUSPEND {$protocol}/{$user}: " . trim((string) ($dbInfo['output'] ?? '')));

        $acc = \App\Models\VpnAccount::where('service', $protocol)->where('vpn_username', $user)->first();
        if ($acc) {
            $acc->admin_suspended = ($authUser->role === 'admin');
            $acc->save();
        }

        return back()->with('sweet_success', "Akun $user disuspend.");
    }

    public function unsuspend($protocol, $user)
    {
        $authUser = auth()->user();
        if ($authUser->role === 'customer') {
            $owns = \App\Models\VpnAccount::where('user_id', $authUser->id)
                ->where('service', $protocol)
                ->where('vpn_username', $user)
                ->first();
            if (!$owns) abort(403, 'Unauthorized action.');
            if ($owns->is_trial) {
                return back()->with('sweet_error', 'Akun trial yang telah ditangguhkan tidak dapat diaktifkan kembali secara manual. Silakan lakukan perpanjangan (renew) akun untuk mengaktifkannya kembali.');
            }
            if ($owns->admin_suspended) {
                return back()->with('sweet_error', 'Akun ini disuspend oleh Admin. Anda tidak dapat mengaktifkannya sendiri.');
            }
        }

        $safeUser = escapeshellarg((string) $user);
        if ($protocol === 'ssh') {
            $res = $this->vpn->executeBash("unsuspssh --user {$safeUser}");
        } elseif ($protocol === 'zvpn') {
            $this->vpn->executeBash('netmedia-db unsuspend ' . $safeUser . ' >/dev/null 2>&1 || true');
            $res = $this->vpn->executeBash("unsuspssh --user {$safeUser}");
        } else {
            $scriptMap = [
                'vmess' => 'unsuspws',
                'vless' => 'unsuspvless',
                'trojan' => 'unsusptr',
                'shadowsocks' => 'unsuspss'
            ];
            $cmd = $scriptMap[$protocol] ?? 'unsuspws';
            $this->vpn->executeBash('netmedia-db unsuspend ' . $safeUser . ' >/dev/null 2>&1 || true');
            $res = $this->vpn->executeBash("{$cmd} --user {$safeUser}");
        }
        $this->vpn->executeBash('rm -f ' . escapeshellarg("/etc/netmedia-panel/limit/.state/{$protocol}/{$user}.state"));

        $acc = \App\Models\VpnAccount::where('service', $protocol)->where('vpn_username', $user)->first();
        if ($acc) {
            $acc->admin_suspended = false;
            $acc->save();
        }

        return back()->with('sweet_success', "Akun $user diaktifkan kembali.");
    }

    public function delete($protocol, $user)
    {
        $authUser = auth()->user();
        if ($authUser->role === 'customer') {
            $owns = \App\Models\VpnAccount::where('user_id', $authUser->id)
                ->where('service', $protocol)
                ->where('vpn_username', $user)
                ->exists();
            if (!$owns) abort(403, 'Unauthorized action.');
        }

        if ($protocol === 'ssh') {
            $safeUser = escapeshellarg((string) $user);
            $limitFile = escapeshellarg('/etc/netmedia-panel/limit/ssh_' . $user . '_ip');
            $suspFile = escapeshellarg('/etc/netmedia-panel/suspended/ssh/' . $user);
            $stateFile = escapeshellarg('/etc/netmedia-panel/limit/.state/ssh/' . $user . '.state');
            $quotaFile = escapeshellarg('/etc/ssh/' . $user);
            $htmlFile = escapeshellarg('/var/www/html/ssh-' . $user . '.txt');
            $userRegex = escapeshellarg('/^\(#ssh#\|###\) ' . $user . ' /d');
            $this->vpn->executeBash(
                "netmedia-db delete {$safeUser} >/dev/null 2>&1 || true; userdel -f {$safeUser} 2>/dev/null || true; "
                . "rm -f {$limitFile} {$suspFile} {$stateFile} {$quotaFile} {$htmlFile}; "
                . "[[ -f /etc/ssh/.ssh.db ]] && sed -i {$userRegex} /etc/ssh/.ssh.db 2>/dev/null || true"
            );
        } elseif ($protocol === 'zvpn') {
            // ZVPN: hapus dari users.db + user OS + limit ip.
            $safeUser = escapeshellarg((string) $user);
            $limitFile = escapeshellarg('/etc/netmedia-panel/limit/zvpn_' . $user . '_ip');
            $stateFile = escapeshellarg('/etc/netmedia-panel/limit/.state/zvpn/' . $user . '.state');
            $this->vpn->executeBash(
                "netmedia-db delete {$safeUser} >/dev/null 2>&1 || true; userdel -f {$safeUser} 2>/dev/null || true; "
                . "rm -f {$limitFile} {$stateFile}; "
                . "systemctl restart netmedia-zivpn >/dev/null 2>&1 || true; systemctl restart netmedia-xray >/dev/null 2>&1 || true"
            );
        } else {
            // NETMEDIA: akun xray hidup di /etc/netmedia-panel/users.db; hapus dari sana lalu regenerasi config.
            $safeUser = escapeshellarg((string) $user);
            $this->vpn->executeBash('netmedia-db delete ' . $safeUser . ' >/dev/null 2>&1 || true');
            $this->vpn->executeBash(
                'rm -f ' . escapeshellarg("/etc/netmedia-panel/limit/{$protocol}_{$user}_quota")
                . ' ' . escapeshellarg("/etc/netmedia-panel/limit/{$protocol}_{$user}_ip")
                . ' ' . escapeshellarg("/etc/netmedia-panel/limit/{$protocol}_{$user}_susp")
                . ' ' . escapeshellarg("/etc/netmedia-panel/limit/.state/{$protocol}/{$user}.state")
                . ' 2>/dev/null || true'
            );
            // Regenerasi config dari users.db (sumber kebenaran) lalu restart unit NETMEDIA.
            $res = $this->vpn->executeBash(
                'NETMEDIA_CODE_DIR=${NETMEDIA_CODE_DIR:-/opt/netmedia-panel}; '
                . 'if [ -x "$NETMEDIA_CODE_DIR/lib/gen-xray.sh" ]; then '
                . 'bash "$NETMEDIA_CODE_DIR/lib/gen-xray.sh" > /etc/netmedia-panel/conf/config.json.tmp '
                . '&& mv /etc/netmedia-panel/conf/config.json.tmp /etc/netmedia-panel/conf/config.json '
                . '&& systemctl restart netmedia-xray; else echo "gen-xray.sh tidak ditemukan" >&2; exit 1; fi'
            );
            Log::info("DELETE $protocol/$user result: " . ($res['output'] ?? ''));
        }

        // Always clean NETMEDIA registry too (users.db is the single source of truth)
        $dbDel = $this->vpn->executeBash('netmedia-db delete ' . escapeshellarg((string) $user) . ' >/dev/null 2>&1 || true');
        Log::info("DELETE DB result: " . trim((string) ($dbDel['output'] ?? '')));
        
        // Remove from local vpn_accounts tracking and process refund if applicable
        $acc = \App\Models\VpnAccount::where('vpn_username', $user)->where('service', $protocol)->first();
        if ($acc) {
            $isRefunded = false;
            if (!$acc->is_trial && $acc->created_at && $acc->created_at->diffInMinutes(now()) <= 15) {
                // Find related purchase transaction
                $tx = \App\Models\Transaction::where('user_id', $acc->user_id)
                    ->whereIn('type', ['vpn_purchase', 'vpn_purchase_qris'])
                    ->where('status', 'success')
                    ->where(function($q) use ($user, $protocol) {
                        $q->where('metadata', 'LIKE', '%"username":"'.$user.'"%')
                          ->orWhere('description', 'LIKE', "Pembuatan VPN $protocol ($user) %Hari%");
                    })
                    ->latest()
                    ->first();

                if ($tx && $tx->amount > 0) {
                    $owner = \App\Models\User::find($acc->user_id);
                    if ($owner) {
                        $owner->balance += $tx->amount;
                        $owner->save();
                        
                        \App\Models\Transaction::create([
                            'reference' => 'REFUND-' . strtoupper(\Illuminate\Support\Str::random(10)),
                            'user_id' => $owner->id,
                            'type' => 'refund',
                            'amount' => $tx->amount,
                            'total_amount' => $tx->amount,
                            'status' => 'success',
                            'description' => "Refund Hapus VPN $protocol ($user) < 15 Menit"
                        ]);
                        
                        \App\Models\Notification::create([
                            'user_id' => $owner->id,
                            'type' => 'order',
                            'message' => "Akun VPN $protocol ($user) dihapus dalam batas 15 menit. Dana Rp " . number_format($tx->amount, 0, ',', '.') . " telah dikembalikan ke Saldo Akun."
                        ]);
                        $isRefunded = true;
                    }
                }
            }
            $acc->delete();
            
            if ($isRefunded) {
                return back()->with('sweet_success', "Akun $user berhasil dihapus dan saldo telah direfund ke akun Anda.");
            }
        }

        return back()->with('sweet_success', "Akun $user berhasil dihapus.");
    }

    public function checkUsername(Request $request)
    {
        $username = $request->query('username');
        if (!$username) {
            return response()->json(['exists' => false]);
        }

        // NETMEDIA: cek users.db (sumber kebenaran) + user OS (SSH/OVPN/ZVPN lewat PAM)
        $safeUser = escapeshellarg((string) $username);
        $inDb = !empty(trim((string) ($this->vpn->executeBash('netmedia-db info ' . $safeUser)['output'] ?? '')));
        $resSsh = $this->vpn->executeBash('id -u ' . $safeUser . ' >/dev/null 2>&1 && echo 1 || echo 0');
        $sshOut = explode("\n", trim((string) ($resSsh['output'] ?? '')));
        $inSsh = intval(end($sshOut)) === 1;

        return response()->json([
            'exists' => ($inDb || $inSsh)
        ]);
    }
}
