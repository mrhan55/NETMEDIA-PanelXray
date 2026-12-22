<?php

return [
    // Fail-closed by default in production ('true'); PHPUnit sets PANEL_LICENSE_ENFORCE=false for non-license tests
    'enforce' => env('PANEL_LICENSE_ENFORCE', true),
    'license_dir' => env('PANEL_LICENSE_DIR', '/etc/panelxray'),
    'machine_id_override' => env('PANEL_LICENSE_MACHINE_ID_OVERRIDE', null),
];
