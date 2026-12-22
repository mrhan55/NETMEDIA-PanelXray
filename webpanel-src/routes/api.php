<?php

use Illuminate\Support\Facades\Route;
use App\Http\Controllers\AuthController;
use App\Http\Controllers\Api\ExternalVpnApiController;
use App\Http\Middleware\VerifyPanelLicense;

Route::post('/internal/approve-token', [AuthController::class, 'approveToken'])
    ->middleware([VerifyPanelLicense::class]);

Route::prefix('v1/vpn')
    ->middleware(['external.vpn.api', VerifyPanelLicense::class, 'throttle:60,1'])
    ->group(function () {
        Route::post('/license/sync', [ExternalVpnApiController::class, 'syncLicense']);
        Route::get('/health', [ExternalVpnApiController::class, 'health']);
        Route::get('/check-username', [ExternalVpnApiController::class, 'checkUsername']);
        Route::get('/traffic', [ExternalVpnApiController::class, 'traffic']);
        Route::get('/accounts', [ExternalVpnApiController::class, 'index']);
        Route::get('/accounts/{protocol}/{username}/devices', [ExternalVpnApiController::class, 'devices']);
        Route::get('/accounts/{protocol}/{username}', [ExternalVpnApiController::class, 'show']);
        Route::post('/accounts', [ExternalVpnApiController::class, 'store']);
        Route::post('/accounts/{protocol}/{username}/update', [ExternalVpnApiController::class, 'update']);
        Route::post('/accounts/{protocol}/{username}/renew', [ExternalVpnApiController::class, 'renew']);
        Route::post('/accounts/{protocol}/{username}/reduce', [ExternalVpnApiController::class, 'reduce']);
        Route::post('/accounts/{protocol}/{username}/suspend', [ExternalVpnApiController::class, 'suspend']);
        Route::post('/accounts/{protocol}/{username}/unsuspend', [ExternalVpnApiController::class, 'unsuspend']);
        Route::delete('/accounts/{protocol}/{username}', [ExternalVpnApiController::class, 'destroy']);

        // Remote Pure API Mode & One-Time Admin Recovery Endpoints (HMAC-signed)
        Route::get('/pure-api', [ExternalVpnApiController::class, 'pureApiStatus']);
        Route::post('/pure-api', [ExternalVpnApiController::class, 'updatePureApi']);
        Route::post('/pure-api/admin-link', [ExternalVpnApiController::class, 'createAdminRecoveryLink']);

        // Remote SSH Banner Management (OpenSSH & Dropbear, HMAC-signed)
        Route::get('/ssh-banner', [ExternalVpnApiController::class, 'sshBanner']);
        Route::post('/ssh-banner', [ExternalVpnApiController::class, 'updateSshBanner']);
    });
