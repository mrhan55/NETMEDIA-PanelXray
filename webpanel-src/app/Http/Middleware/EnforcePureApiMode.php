<?php

namespace App\Http\Middleware;

use App\Services\PureApiService;
use Closure;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;
use Symfony\Component\HttpFoundation\Response;

class EnforcePureApiMode
{
    public function __construct(
        protected PureApiService $pureApi
    ) {}

    public function handle(Request $request, Closure $next): Response
    {
        // Always keep REST API, internal bot API, healthcheck, and payment listeners intact
        if ($request->is('api/*', 'api', 'up', 'listener/*')) {
            return $next($request);
        }

        $config = $this->pureApi->getConfig();
        if (!$config['enabled']) {
            return $next($request);
        }

        $redirectUrl = $config['redirect_url'];

        // Hard lock via .env PURE_API_BLOCK_ALL_WEB=true blocks all web pages including /login & /admin
        if ($config['block_all_web']) {
            return $this->denyOrRedirect($request, $redirectUrl);
        }

        // Authenticated user handling: admins allowed, non-admins immediately logged out & redirected
        if (Auth::check()) {
            $user = Auth::user();
            if ($user && $user->role === 'admin') {
                return $next($request);
            }

            Auth::logout();
            if ($request->hasSession()) {
                $request->session()->invalidate();
                $request->session()->regenerateToken();
            }

            return $this->denyOrRedirect($request, $redirectUrl);
        }

        // Guest access: one-time recovery_token generated via HMAC REST API or CLI
        if ($request->query->has('recovery_token')) {
            $providedToken = (string) $request->query('recovery_token', '');
            if ($this->pureApi->consumeRecoveryToken($providedToken)) {
                if ($request->hasSession()) {
                    $request->session()->put('pure_api_admin_bypass', true);
                }

                // Always redirect cleanly to /login so the one-time token is stripped from the browser URL
                return redirect()->route('login')
                    ->header('Cache-Control', 'no-store, no-cache, must-revalidate, max-age=0');
            }

            if ($request->hasSession()) {
                $request->session()->forget('pure_api_admin_bypass');
            }

            return $this->denyOrRedirect($request, $redirectUrl);
        }

        // Guest access: static Admin Access Key escape hatch
        $adminKey = $config['admin_key'];
        if ($request->query->has('admin_key')) {
            $providedKey = (string) $request->query('admin_key', '');
            if ($adminKey !== '' && $providedKey !== '' && hash_equals($adminKey, $providedKey)) {
                if ($request->hasSession()) {
                    $request->session()->put('pure_api_admin_bypass', true);
                }
                if ($request->is('login', 'login/*')) {
                    return $next($request);
                }

                return redirect()->route('login');
            }

            if ($request->hasSession()) {
                $request->session()->forget('pure_api_admin_bypass');
            }

            return $this->denyOrRedirect($request, $redirectUrl);
        }

        // Allow /login and /logout when this browser session has already passed admin_key or recovery_token
        $hasBypassSession = $request->hasSession() && $request->session()->get('pure_api_admin_bypass') === true;
        if ($hasBypassSession && $request->is('login', 'login/*', 'logout')) {
            return $next($request);
        }

        return $this->denyOrRedirect($request, $redirectUrl);
    }

    private function denyOrRedirect(Request $request, string $redirectUrl): Response
    {
        if ($request->expectsJson()) {
            return response()->json([
                'ok' => false,
                'message' => 'Web panel is disabled (Pure API mode). Please visit ' . $redirectUrl,
                'redirect_url' => $redirectUrl,
            ], 403)->header('Cache-Control', 'no-store, no-cache, must-revalidate');
        }

        return redirect()->away($redirectUrl, 302)
            ->header('Cache-Control', 'no-store, no-cache, must-revalidate, max-age=0');
    }
}
