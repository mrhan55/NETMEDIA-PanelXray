<?php

namespace App\Console\Commands;

use App\Models\User;
use Illuminate\Console\Command;

class WebpanelAdminCommand extends Command
{
    protected $signature = 'webpanel:admin
        {action=status : Action to execute: status, ensure, reset}
        {--username= : Admin username (default: admin or first existing admin)}
        {--password= : New password (min 8 chars; auto-generated if omitted)}
        {--email= : Admin email when creating a new admin}
        {--name=Administrator : Display name when creating a new admin}
        {--domain= : Optional panel domain for default admin email}
        {--generate : Force generate a random strong password}
        {--json : Output result as JSON}';

    protected $description = 'Inspect, auto-create, or reset WebPanel Laravel administrator login credentials';

    public function handle(): int
    {
        $action = strtolower(trim((string) $this->argument('action')));

        return match ($action) {
            'status' => $this->handleStatus(),
            'ensure' => $this->handleEnsure(),
            'reset' => $this->handleReset(),
            default => $this->failResult("Aksi tidak dikenal: '{$action}'. Gunakan: status, ensure, atau reset.", self::INVALID),
        };
    }

    private function handleStatus(): int
    {
        $admins = User::query()
            ->where('role', 'admin')
            ->orderBy('id')
            ->get()
            ->map(fn (User $u) => $this->serializeUser($u))
            ->values()
            ->all();

        $payload = [
            'ok' => true,
            'action' => 'status',
            'count' => count($admins),
            'admins' => $admins,
        ];

        if ($this->option('json')) {
            $this->line(json_encode($payload, JSON_UNESCAPED_SLASHES));
            return self::SUCCESS;
        }

        $this->info('=== Daftar Admin WebPanel ===');
        if (empty($admins)) {
            $this->warn('Belum ada akun admin terdaftar di database.');
            $this->line('Jalankan `php artisan webpanel:admin ensure` atau `reset-webpanel-admin` untuk membuatnya.');
            return self::SUCCESS;
        }

        foreach ($admins as $idx => $admin) {
            $num = $idx + 1;
            $uname = $admin['username'] !== '' ? $admin['username'] : '(belum diset - login via Telegram)';
            $this->line("[{$num}] Username : {$uname}");
            $this->line("    Nama     : {$admin['name']}");
            $this->line("    Email    : {$admin['email']}");
            $this->line("    Status   : {$admin['status']}");
            if (!empty($admin['telegram_id'])) {
                $this->line("    Telegram : {$admin['telegram_id']}");
            }
        }

        return self::SUCCESS;
    }

    private function handleEnsure(): int
    {
        $existingAdmins = User::query()
            ->where('role', 'admin')
            ->orderBy('id')
            ->get();

        if ($existingAdmins->isNotEmpty()) {
            $admins = $existingAdmins->map(fn (User $u) => $this->serializeUser($u))->values()->all();
            $payload = [
                'ok' => true,
                'action' => 'ensure',
                'created' => false,
                'message' => 'Akun admin sudah tersedia; password lama tidak diubah.',
                'admins' => $admins,
            ];

            if ($this->option('json')) {
                $this->line(json_encode($payload, JSON_UNESCAPED_SLASHES));
                return self::SUCCESS;
            }

            $this->info('Akun admin sudah ada (password tidak diubah):');
            foreach ($admins as $admin) {
                $this->line(' - Username: ' . ($admin['username'] !== '' ? $admin['username'] : '(kosong)') . ' | Email: ' . $admin['email']);
            }
            $this->line('Gunakan `reset-webpanel-admin` (Menu 6 -> [24]) jika ingin mereset password.');
            return self::SUCCESS;
        }

        $requestedUsername = trim((string) ($this->option('username') ?? ''));
        if ($requestedUsername !== '' && !$this->isValidUsername($requestedUsername)) {
            return $this->failResult('Username harus 3-50 karakter dan hanya boleh huruf, angka, titik, underscore, atau strip.', self::INVALID);
        }

        $username = $this->resolveAvailableUsername($requestedUsername !== '' ? $requestedUsername : 'admin');
        $passwordResult = $this->resolvePassword();
        if ($passwordResult['error'] !== null) {
            return $this->failResult($passwordResult['error'], self::INVALID);
        }

        $plainPassword = $passwordResult['password'];
        $email = $this->resolveAvailableEmail($username, $this->option('email'), $this->option('domain'));
        $name = trim((string) ($this->option('name') ?: 'Administrator'));

        $admin = User::create([
            'name' => $name,
            'username' => $username,
            'email' => $email,
            'password' => $plainPassword,
            'role' => 'admin',
            'status' => 'active',
            'vpn_account_limit' => 999999,
        ]);

        $payload = [
            'ok' => true,
            'action' => 'ensure',
            'created' => true,
            'message' => 'Akun admin default berhasil dibuat.',
            'user' => $this->serializeUser($admin),
            'password' => $plainPassword,
        ];

        if ($this->option('json')) {
            $this->line(json_encode($payload, JSON_UNESCAPED_SLASHES));
            return self::SUCCESS;
        }

        $this->info('=== Akun Admin WebPanel Dibuat ===');
        $this->line("Username : {$admin->username}");
        $this->line("Password : {$plainPassword}");
        $this->line("Email    : {$admin->email}");
        return self::SUCCESS;
    }

    private function handleReset(): int
    {
        $requestedUsername = trim((string) ($this->option('username') ?? ''));
        if ($requestedUsername !== '' && !$this->isValidUsername($requestedUsername)) {
            return $this->failResult('Username harus 3-50 karakter dan hanya boleh huruf, angka, titik, underscore, atau strip.', self::INVALID);
        }

        $passwordResult = $this->resolvePassword();
        if ($passwordResult['error'] !== null) {
            return $this->failResult($passwordResult['error'], self::INVALID);
        }
        $plainPassword = $passwordResult['password'];

        $created = false;
        $user = null;

        if ($requestedUsername !== '') {
            $user = User::query()->where('username', $requestedUsername)->first();
            if (!$user) {
                // Jika ada admin eksisting yang belum memiliki username (misal dari login Telegram), lengkapi akun tersebut.
                $namelessAdmin = User::query()
                    ->where('role', 'admin')
                    ->where(function ($q) {
                        $q->whereNull('username')->orWhere('username', '');
                    })
                    ->orderBy('id')
                    ->first();

                if ($namelessAdmin) {
                    $namelessAdmin->username = $requestedUsername;
                    $user = $namelessAdmin;
                }
            }
        } else {
            $user = User::query()->where('role', 'admin')->orderBy('id')->first();
        }

        if ($user) {
            if (empty($user->username)) {
                $user->username = $this->resolveAvailableUsername('admin');
            }
            $user->password = $plainPassword;
            $user->role = 'admin';
            $user->status = 'active';
            if ((int) ($user->vpn_account_limit ?? 0) < 999999) {
                $user->vpn_account_limit = 999999;
            }
            $user->save();
        } else {
            $username = $this->resolveAvailableUsername($requestedUsername !== '' ? $requestedUsername : 'admin');
            $email = $this->resolveAvailableEmail($username, $this->option('email'), $this->option('domain'));
            $name = trim((string) ($this->option('name') ?: 'Administrator'));

            $user = User::create([
                'name' => $name,
                'username' => $username,
                'email' => $email,
                'password' => $plainPassword,
                'role' => 'admin',
                'status' => 'active',
                'vpn_account_limit' => 999999,
            ]);
            $created = true;
        }

        $payload = [
            'ok' => true,
            'action' => 'reset',
            'created' => $created,
            'message' => $created ? 'Akun admin baru berhasil dibuat.' : 'Password admin berhasil direset.',
            'user' => $this->serializeUser($user),
            'password' => $plainPassword,
        ];

        if ($this->option('json')) {
            $this->line(json_encode($payload, JSON_UNESCAPED_SLASHES));
            return self::SUCCESS;
        }

        $this->info($created ? '=== Akun Admin Baru Dibuat ===' : '=== Password Admin Direset ===');
        $this->line("Username : {$user->username}");
        $this->line("Password : {$plainPassword}");
        $this->line("Email    : {$user->email}");
        $this->line("Status   : {$user->status}");
        return self::SUCCESS;
    }

    private function resolvePassword(): array
    {
        $forceGenerate = (bool) $this->option('generate');
        $rawPassword = $this->option('password');

        if ($forceGenerate || $rawPassword === null || $rawPassword === '') {
            return [
                'password' => $this->generateStrongPassword(14),
                'error' => null,
            ];
        }

        $password = (string) $rawPassword;
        if (strlen($password) < 8) {
            return [
                'password' => '',
                'error' => 'Password minimal harus 8 karakter.',
            ];
        }

        return [
            'password' => $password,
            'error' => null,
        ];
    }

    private function generateStrongPassword(int $length = 14): string
    {
        $upper = 'ABCDEFGHJKLMNPQRSTUVWXYZ';
        $lower = 'abcdefghijkmnopqrstuvwxyz';
        $digits = '23456789';
        $symbols = '@#%+-=';
        $all = $upper . $lower . $digits . $symbols;

        $chars = [
            $upper[random_int(0, strlen($upper) - 1)],
            $lower[random_int(0, strlen($lower) - 1)],
            $digits[random_int(0, strlen($digits) - 1)],
            $symbols[random_int(0, strlen($symbols) - 1)],
        ];

        for ($i = count($chars); $i < $length; $i++) {
            $chars[] = $all[random_int(0, strlen($all) - 1)];
        }

        for ($i = count($chars) - 1; $i > 0; $i--) {
            $j = random_int(0, $i);
            [$chars[$i], $chars[$j]] = [$chars[$j], $chars[$i]];
        }

        return implode('', $chars);
    }

    private function isValidUsername(string $username): bool
    {
        return (bool) preg_match('/^[A-Za-z0-9._-]{3,50}$/', $username);
    }

    private function resolveAvailableUsername(string $preferred): string
    {
        $candidate = $preferred;
        $suffix = 1;
        while (User::query()->where('username', $candidate)->exists()) {
            $candidate = $preferred . $suffix;
            $suffix++;
        }

        return $candidate;
    }

    private function resolveAvailableEmail(string $username, mixed $requestedEmail, mixed $domainOpt): string
    {
        $email = trim((string) ($requestedEmail ?? ''));
        if ($email !== '' && filter_var($email, FILTER_VALIDATE_EMAIL) && !User::query()->where('email', $email)->exists()) {
            return $email;
        }

        $domain = trim((string) ($domainOpt ?? ''));
        if ($domain === '') {
            $env = is_readable('/etc/netmedia-panel/env') ? (string) @file_get_contents('/etc/netmedia-panel/env') : '';
            if (preg_match('/^DOMAIN=(.*)$/m', $env, $m)) {
                $domain = trim($m[1]);
            }
        }
        if ($domain === '' && is_readable('/etc/xray/domain')) {
            $domain = trim((string) @file_get_contents('/etc/xray/domain'));
        }
        $domain = strtolower(preg_replace('/[^a-zA-Z0-9.-]/', '', $domain));
        if ($domain === '' || !str_contains($domain, '.')) {
            $domain = 'webpanel.local';
        }

        $baseLocal = strtolower(preg_replace('/[^a-zA-Z0-9._-]/', '', $username)) ?: 'admin';
        $candidate = "{$baseLocal}@{$domain}";
        $suffix = 1;
        while (User::query()->where('email', $candidate)->exists()) {
            $candidate = "{$baseLocal}{$suffix}@{$domain}";
            $suffix++;
        }

        return $candidate;
    }

    private function serializeUser(User $user): array
    {
        return [
            'id' => $user->id,
            'name' => (string) $user->name,
            'username' => (string) ($user->username ?? ''),
            'email' => (string) $user->email,
            'role' => (string) $user->role,
            'status' => (string) $user->status,
            'telegram_id' => $user->telegram_id ? (string) $user->telegram_id : null,
        ];
    }

    private function failResult(string $message, int $code): int
    {
        if ($this->option('json')) {
            $this->line(json_encode([
                'ok' => false,
                'message' => $message,
            ], JSON_UNESCAPED_SLASHES));
            return $code;
        }

        $this->error($message);
        return $code;
    }
}
