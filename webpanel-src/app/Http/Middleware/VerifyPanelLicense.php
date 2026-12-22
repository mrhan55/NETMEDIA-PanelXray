<?php

namespace App\Http\Middleware;

use App\Services\PanelLicenseGuardService;
use Closure;
use Illuminate\Http\Request;
use Symfony\Component\HttpFoundation\Response;

class VerifyPanelLicense
{
    public function __construct(
        protected PanelLicenseGuardService $guard
    ) {}

    public function handle(Request $request, Closure $next): Response
    {
        if (
            $request->is('license/refresh')
            || $request->is('up')
            || $request->is('api/v1/vpn/license/sync')
        ) {
            return $next($request);
        }

        if (!$this->guard->shouldEnforce()) {
            return $next($request);
        }

        $result = $this->guard->verify();
        if (!empty($result['valid'])) {
            return $next($request);
        }

        $status = (string) ($result['status'] ?? 'INVALID');
        $message = (string) ($result['message'] ?? 'Lisensi PanelXray tidak aktif.');

        if ($request->is('api/*') || $request->expectsJson()) {
            return response()->json([
                'success' => false,
                'ok' => false,
                'code' => 'license_locked',
                'status' => $status,
                'message' => $message,
            ], 403);
        }

        $payload = is_array($result['payload'] ?? null) ? $result['payload'] : [];

        return response()->view('errors.license_locked', [
            'status' => $status,
            'message' => $message,
            'licenseLabel' => (string) ($payload['label'] ?? ''),
            'licenseExpiry' => (string) ($payload['expires_at'] ?? ''),
            'host' => (string) $request->getHost(),
            'refreshUrl' => route('panel.license.refresh'),
            'loginUrl' => route('login'),
        ], 403);
    }
}
