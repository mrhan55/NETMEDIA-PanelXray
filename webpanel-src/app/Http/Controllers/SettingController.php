<?php

namespace App\Http\Controllers;

use Illuminate\Http\Request;
use App\Models\Setting;
use App\Models\Price;
use App\Services\SshBannerService;
use InvalidArgumentException;

class SettingController extends Controller
{
    public function index(SshBannerService $bannerService)
    {
        $prices = Price::all()->keyBy('protocol');
        
        $settings = Setting::all()->pluck('value', 'key');

        try {
            $sshBanner = $bannerService->getStatus();
            $sshBannerError = null;
        } catch (\Throwable $e) {
            $sshBanner = [
                'enabled' => false,
                'content' => '',
                'bytes' => 0,
                'max_bytes' => SshBannerService::MAX_BYTES,
                'banner_file' => SshBannerService::BANNER_FILE,
                'sshd_configured' => false,
                'dropbear_configured' => false,
                'updated_at' => null,
            ];
            $sshBannerError = $e->getMessage();
        }
        
        return view('admin.settings', compact('prices', 'settings', 'sshBanner', 'sshBannerError'));
    }

    public function updatePrices(Request $request)
    {
        $data = $request->validate([
            'prices.*.price' => 'required|numeric|min:0',
            'max_ip_limit' => 'nullable|integer|min:0',
        ]);

        foreach ($request->prices as $protocol => $values) {
            Price::updateOrCreate(
                ['protocol' => $protocol],
                ['price' => $values['price'], 'days' => 30] // Default base is 30 days or unit cost
            );
        }

        if ($request->has('extra_ip_price')) {
            Price::updateOrCreate(
                ['protocol' => 'add_ip'],
                ['price' => $request->extra_ip_price, 'days' => null]
            );
        }

        if ($request->has('max_ip_limit')) {
            Setting::updateOrCreate(
                ['key' => 'max_ip_limit'],
                ['value' => $request->max_ip_limit]
            );
        }

        return back()->with('sweet_success', 'Harga layanan berhasil diperbarui!');
    }

    public function updatePayment(Request $request)
    {
        $request->validate([
            'qris_payload' => 'required|string',
            'payment_secret_key' => 'required|string',
        ]);

        Setting::updateOrCreate(['key' => 'qris_payload'], ['value' => $request->qris_payload]);
        Setting::updateOrCreate(['key' => 'payment_secret_key'], ['value' => $request->payment_secret_key]);

        // Sync to .env
        $this->setEnvValue('PAYMENT_SECRET_KEY', $request->payment_secret_key);

        return back()->with('sweet_success', 'Pengaturan pembayaran berhasil diperbarui!');
    }

    public function updateAnnouncement(Request $request)
    {
        $request->validate([
            'login_announcement' => 'required|string',
        ]);

        Setting::updateOrCreate(['key' => 'login_announcement'], ['value' => $request->login_announcement]);

        return back()->with('sweet_success', 'Pengumuman halaman login berhasil diperbarui!');
    }

    public function updateBotSettings(Request $request)
    {
        $request->validate([
            'bot_mode' => 'required|in:admin_only,sales',
            'bot_trial_enabled' => 'nullable|string',
            'bot_trial_days' => 'required|integer|min:1',
            'bot_default_ssh_limit' => 'required|integer|min:0',
            'bot_default_xray_limit' => 'required|integer|min:0',
        ]);

        Setting::updateOrCreate(['key' => 'bot_mode'], ['value' => $request->bot_mode]);
        Setting::updateOrCreate(
            ['key' => 'bot_trial_enabled'],
            ['value' => $request->has('bot_trial_enabled') ? 'true' : 'false']
        );
        Setting::updateOrCreate(['key' => 'bot_trial_days'], ['value' => $request->bot_trial_days]);
        Setting::updateOrCreate(['key' => 'bot_default_ssh_limit'], ['value' => $request->bot_default_ssh_limit]);
        Setting::updateOrCreate(['key' => 'bot_default_xray_limit'], ['value' => $request->bot_default_xray_limit]);

        // Sync to .env
        $this->setEnvValue('BOT_MODE', $request->bot_mode);
        $this->setEnvValue('BOT_TRIAL_ENABLED', $request->has('bot_trial_enabled') ? 'true' : 'false');
        $this->setEnvValue('BOT_TRIAL_DAYS', $request->bot_trial_days);

        // Restart bot service to apply settings if bot is active
        try {
            $vpnService = app(\App\Services\VpnService::class);
            $vpnService->executeBash("systemctl restart kyt");
        } catch (\Exception $e) {
            // Ignore if service command fails
        }

        return back()->with('sweet_success', 'Pengaturan bot Telegram berhasil diperbarui!');
    }

    public function updateExternalApi(Request $request)
    {
        $request->validate([
            'external_api_enabled' => 'nullable|string',
            'external_api_ip_allowlist' => 'nullable|string|max:1000',
        ]);

        $enabled = $request->has('external_api_enabled') ? 'true' : 'false';
        Setting::updateOrCreate(['key' => 'external_api_enabled'], ['value' => $enabled]);
        Setting::updateOrCreate(
            ['key' => 'external_api_ip_allowlist'],
            ['value' => trim((string) $request->input('external_api_ip_allowlist', ''))]
        );

        return back()->with('sweet_success', 'Pengaturan External REST API berhasil disimpan!');
    }

    public function regenerateExternalApiCredentials(Request $request)
    {
        $plainToken = 'vpnx_' . bin2hex(random_bytes(24));
        $plainHmac = bin2hex(random_bytes(32));

        Setting::updateOrCreate(['key' => 'external_api_token_hash'], ['value' => hash('sha256', $plainToken)]);
        Setting::updateOrCreate(['key' => 'external_api_token_prefix'], ['value' => substr($plainToken, 0, 12) . '...']);
        Setting::updateOrCreate(
            ['key' => 'external_api_hmac_secret'],
            ['value' => \Illuminate\Support\Facades\Crypt::encryptString($plainHmac)]
        );
        Setting::updateOrCreate(['key' => 'external_api_enabled'], ['value' => 'true']);

        return back()
            ->with('sweet_success', 'Kredensial External REST API baru berhasil dibuat. Salin sekarang karena hanya ditampilkan sekali!')
            ->with('generated_external_api_token', $plainToken)
            ->with('generated_external_api_hmac', $plainHmac);
    }

    public function updatePureApiMode(Request $request)
    {
        $request->validate([
            'pure_api_mode' => 'nullable|string',
            'pure_api_redirect_url' => ['required', 'url', 'regex:/^https?:\/\//i', 'max:500'],
            'pure_api_admin_key' => 'nullable|string|max:120',
        ], [
            'pure_api_redirect_url.required' => 'URL tujuan redirect wajib diisi.',
            'pure_api_redirect_url.url' => 'URL tujuan redirect harus berupa URL valid (mis. https://belajaridn.id).',
            'pure_api_redirect_url.regex' => 'URL tujuan redirect harus diawali http:// atau https://.',
        ]);

        $enabled = $request->has('pure_api_mode') ? 'true' : 'false';
        $redirectUrl = trim((string) $request->input('pure_api_redirect_url', 'https://belajaridn.id'));
        $adminKey = trim((string) $request->input('pure_api_admin_key', ''));

        // Auto-generate an admin escape key if enabling Pure API Mode without one set yet
        if ($enabled === 'true' && $adminKey === '') {
            $existingKey = (string) (Setting::where('key', 'pure_api_admin_key')->value('value') ?? '');
            $adminKey = $existingKey !== '' ? $existingKey : ('adm_' . bin2hex(random_bytes(12)));
        }

        Setting::updateOrCreate(['key' => 'pure_api_mode'], ['value' => $enabled]);
        Setting::updateOrCreate(['key' => 'pure_api_redirect_url'], ['value' => $redirectUrl]);
        if ($request->has('pure_api_admin_key') || $adminKey !== '') {
            Setting::updateOrCreate(['key' => 'pure_api_admin_key'], ['value' => $adminKey]);
        }

        $this->setEnvValue('PURE_API_MODE', $enabled);
        $this->setEnvValue('PURE_API_REDIRECT_URL', $redirectUrl);

        return back()->with(
            'sweet_success',
            $enabled === 'true'
                ? 'Mode Pure API Server aktif! Pengunjung publik akan otomatis dialihkan ke ' . $redirectUrl . '.'
                : 'Mode Pure API Server dinonaktifkan. Panel web kembali dapat diakses seperti biasa.'
        );
    }

    public function regeneratePureApiAdminKey()
    {
        $newKey = 'adm_' . bin2hex(random_bytes(12));
        Setting::updateOrCreate(['key' => 'pure_api_admin_key'], ['value' => $newKey]);

        return back()->with('sweet_success', 'Admin Access Key baru berhasil dibuat. Simpan URL login khusus admin di bawah!');
    }

    public function updateSshBanner(Request $request, SshBannerService $bannerService)
    {
        $validated = $request->validate([
            'ssh_banner_enabled' => ['nullable', 'boolean'],
            'ssh_banner_content' => ['nullable', 'string', 'max:' . SshBannerService::MAX_BYTES],
        ]);

        $enabled = $request->boolean('ssh_banner_enabled');
        $content = (string) ($validated['ssh_banner_content'] ?? '');

        try {
            $result = $bannerService->update($content, $enabled);
        } catch (InvalidArgumentException | \RuntimeException $e) {
            return back()->withInput()->with('sweet_error', $e->getMessage());
        }

        $msg = !empty($result['enabled'])
            ? 'Banner SSH berhasil diperbarui & disinkronkan ke OpenSSH/Dropbear' . (!empty($result['zero_disconnect']) ? ' (tanpa memutus koneksi aktif).' : '.')
            : 'Banner SSH berhasil dinonaktifkan.';

        return back()->with('sweet_success', $msg);
    }

    private function setEnvValue($key, $value)
    {
        $path = base_path('.env');
        if (file_exists($path)) {
            $content = file_get_contents($path);
            
            // Normalize value (escape quotes if any)
            $escaped = str_replace('"', '\\"', $value);
            
            if (preg_match("/^{$key}=/m", $content)) {
                $content = preg_replace("/^{$key}=.*/m", "{$key}=\"{$escaped}\"", $content);
            } else {
                $content .= "\n{$key}=\"{$escaped}\"\n";
            }
            file_put_contents($path, $content);
        }
    }
}
