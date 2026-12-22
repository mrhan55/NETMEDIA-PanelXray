<?php

namespace App\Services;

class XrayConfigModifier
{
    public static function deleteAccount($configPath, $marker, $username)
    {
        if (!file_exists($configPath)) return false;

        $lines = file($configPath);
        $nextLines = [];
        $changed = false;
        $skipNextClient = false;
        $prevOtherMarker = false;
        $allMarkers = ['###', '#&', '#!', '#!#'];
        $otherMarkers = array_values(array_diff($allMarkers, [$marker]));
        $emailPattern = '/"email"\s*:\s*"' . preg_quote((string) $username, '/') . '"/i';

        foreach ($lines as $line) {
            $trimmed = ltrim($line);
            if ($skipNextClient) {
                if (
                    strpos($trimmed, '},{') === 0
                    || str_contains($line, '"id"')
                    || str_contains($line, '"password"')
                    || str_contains($line, '"method"')
                ) {
                    $changed = true;
                    $skipNextClient = false;
                    $prevOtherMarker = false;
                    continue;
                }
                $skipNextClient = false;
            }

            $parts = preg_split('/\s+/', trim($line));
            if (count($parts) >= 2 && $parts[0] === $marker && strtolower($parts[1]) === strtolower((string) $username)) {
                $changed = true;
                $skipNextClient = true;
                $prevOtherMarker = false;
                continue;
            }

            if (
                !$prevOtherMarker
                && preg_match($emailPattern, $line)
                && (
                    strpos($trimmed, '},{') === 0
                    || str_contains($line, '"id"')
                    || str_contains($line, '"password"')
                    || str_contains($line, '"method"')
                )
            ) {
                $changed = true;
                $prevOtherMarker = false;
                continue;
            }

            $prevOtherMarker = count($parts) >= 2 && in_array($parts[0], $otherMarkers, true);
            $nextLines[] = $line;
        }

        if ($changed) {
            file_put_contents($configPath, implode("", $nextLines));
            return true;
        }
        return false;
    }

    public static function updateExpiry($configPath, $marker, $username, $newExpiry)
    {
        if (!file_exists($configPath)) return false;
        
        $lines = file($configPath);
        $nextLines = [];
        $changed = false;
        
        foreach ($lines as $line) {
            $parts = preg_split('/\s+/', trim($line));
            if (count($parts) >= 3 && $parts[0] === $marker && strtolower($parts[1]) === strtolower($username)) {
                $nextLines[] = "$marker $username $newExpiry\n";
                $changed = true;
            } else {
                $nextLines[] = $line;
            }
        }
        
        if ($changed) {
            file_put_contents($configPath, implode("", $nextLines));
            return true;
        }
        return false;
    }
}
