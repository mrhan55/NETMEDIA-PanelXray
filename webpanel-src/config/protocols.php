<?php

return [
    /*
    |--------------------------------------------------------------------------
    | Protokol yang ditampilkan di panel
    |--------------------------------------------------------------------------
    |
    | Shadowsocks sengaja disembunyikan (false) karena belum dipakai.
    | Saat nanti diinstal dan dijual lagi: set NETMEDIA_ENABLE_SHADOWSOCKS=true
    | di .env (atau ubah default di sini menjadi true), lalu jalankan
    | `php artisan config:clear`. Menu, harga, dan pilihan protokol akan
    | muncul kembali tanpa perubahan kode lain.
    |
    */
    'shadowsocks' => (bool) env('NETMEDIA_ENABLE_SHADOWSOCKS', false),
];
