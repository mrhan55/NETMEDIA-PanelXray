<?php

namespace App\Http\Controllers;

use App\Services\PanelLicenseGuardService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;

class LicenseStatusController extends Controller
{
    public function refresh(Request $request, PanelLicenseGuardService $guard): JsonResponse|RedirectResponse
    {
        $result = $guard->syncNow();
        $isValid = !empty($result['valid']);
        $redirectUrl = route('login');

        if ($request->expectsJson() || $request->ajax()) {
            return response()->json([
                'ok' => $isValid,
                'status' => (string) ($result['status'] ?? 'INVALID'),
                'message' => (string) ($result['message'] ?? ''),
                'redirect' => $isValid ? $redirectUrl : null,
            ], $isValid ? 200 : 403);
        }

        if ($isValid) {
            return redirect($redirectUrl)->with('success', $result['message']);
        }

        return redirect()->back()->with('license_refresh_error', $result['message']);
    }
}
