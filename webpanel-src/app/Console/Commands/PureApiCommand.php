<?php

namespace App\Console\Commands;

use App\Services\PureApiService;
use Illuminate\Console\Command;

class PureApiCommand extends Command
{
    protected $signature = 'vpn:pure-api
        {action=status : Action to execute: status, on, off, rotate-key, temp-link}
        {--redirect= : Target redirect URL when enabling Pure API mode}
        {--ttl=15 : Expiry in minutes for temp-link (1-60)}';

    protected $description = 'Manage Pure API Mode, redirect URL, and emergency admin recovery links from CLI';

    public function handle(PureApiService $pureApi): int
    {
        $action = strtolower(trim((string) $this->argument('action')));

        return match ($action) {
            'status' => $this->handleStatus($pureApi),
            'on', 'enable' => $this->handleToggle($pureApi, true),
            'off', 'disable' => $this->handleToggle($pureApi, false),
            'rotate-key' => $this->handleRotateKey($pureApi),
            'temp-link' => $this->handleTempLink($pureApi),
            default => $this->handleInvalidAction($action),
        };
    }

    private function handleStatus(PureApiService $pureApi): int
    {
        $config = $pureApi->getConfig();
        $baseUrl = $pureApi->resolvePanelBaseUrl();

        $this->info('=== Pure API Mode Status ===');
        $this->line('Mode          : ' . ($config['enabled'] ? 'ON (Pure API + Redirect)' : 'OFF (Web Panel Open)'));
        $this->line('Redirect URL  : ' . $config['redirect_url']);
        $this->line('Block All Web : ' . ($config['block_all_web'] ? 'YES (.env PURE_API_BLOCK_ALL_WEB=true)' : 'NO'));

        if ($config['admin_key'] !== '') {
            $this->line('Admin Key     : ' . $config['admin_key']);
            $this->line('Admin Login   : ' . $baseUrl . '/login?admin_key=' . $config['admin_key']);
        } else {
            $this->warn('Admin Key     : (belum diatur - jalankan `php artisan vpn:pure-api rotate-key` atau `temp-link`)');
        }

        return self::SUCCESS;
    }

    private function handleToggle(PureApiService $pureApi, bool $enabled): int
    {
        $redirect = $this->option('redirect');
        if ($redirect !== null && trim((string) $redirect) !== '') {
            $trimmed = trim((string) $redirect);
            if (!preg_match('#^https?://#i', $trimmed) || !filter_var($trimmed, FILTER_VALIDATE_URL)) {
                $this->error('Option --redirect harus berupa URL valid dengan skema http:// atau https://.');
                return self::INVALID;
            }
            $redirect = $trimmed;
        } else {
            $redirect = null;
        }

        $pureApi->update($enabled, $redirect);
        $config = $pureApi->getConfig();
        $baseUrl = $pureApi->resolvePanelBaseUrl();

        if ($enabled) {
            $this->info('Pure API Mode: ENABLED');
            $this->line('Redirect URL : ' . $config['redirect_url']);
            $this->line('Admin Login  : ' . $baseUrl . '/login?admin_key=' . $config['admin_key']);
        } else {
            $this->info('Pure API Mode: DISABLED (Panel web kembali dapat diakses publik).');
        }

        return self::SUCCESS;
    }

    private function handleRotateKey(PureApiService $pureApi): int
    {
        $newKey = $pureApi->rotateAdminKey();
        $baseUrl = $pureApi->resolvePanelBaseUrl();

        $this->info('Admin Access Key berhasil dirotasi.');
        $this->line('Admin Key   : ' . $newKey);
        $this->line('Admin Login : ' . $baseUrl . '/login?admin_key=' . $newKey);

        return self::SUCCESS;
    }

    private function handleTempLink(PureApiService $pureApi): int
    {
        $config = $pureApi->getConfig();
        if ($config['block_all_web']) {
            $this->error('PURE_API_BLOCK_ALL_WEB=true aktif di .env. Ubah menjadi false terlebih dahulu agar link login dapat dipakai.');
            return self::FAILURE;
        }

        $ttl = max(1, min(60, (int) $this->option('ttl')));
        $result = $pureApi->issueRecoveryLink($ttl);

        $this->info('Link recovery sekali pakai berhasil dibuat:');
        $this->line('Login URL   : ' . $result['login_url']);
        $this->line('Berlaku s/d : ' . $result['expires_at'] . ' (' . $ttl . ' menit, 1x pakai)');

        return self::SUCCESS;
    }

    private function handleInvalidAction(string $action): int
    {
        $this->error("Aksi tidak dikenal: '{$action}'.");
        $this->line('Gunakan salah satu: status, on, off, rotate-key, temp-link');

        return self::INVALID;
    }
}
