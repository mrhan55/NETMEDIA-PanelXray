<?php
use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration {
    public function up(): void
    {
        Schema::table('vpn_accounts', function (Blueprint $t) {
            if (!Schema::hasColumn('vpn_accounts', 'sni_config')) {
                $t->string('sni_config', 64)->nullable();
            }
        });
    }

    public function down(): void {}
};
