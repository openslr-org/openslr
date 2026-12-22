<?php

class Resource
{
    public $dir = ''; // directory where data lives (should be absolute pathname)
    public $id = ''; // Numeric code of resource, the same as basename of $dir.
    public $summary = '';
    public $name = '';
    public $category = '';
    public $license = '';
    public $files = array(); // each element of file-list is an array containing
    // the filename, then possibly an explanatory string.
    public $alternate_urls = array(); // each element of alternate_urls is an array
    // containing the alternate URL, then possibly an
    // explanatory string.

    // Resource describes
    public function __construct($dir)
    {
        $this->dir = $dir;
        $this->id = basename($dir);
        if (!is_valid_resource_id($this->id)) {
            if ($this->id !== "." && $this->id !== "..") {
                error_log("Base of directory name $dir is not a valid resource ID");
            }
            $this->dir = '';
            return;
        }
        $info_file = $dir . "/info.txt";
        if (!is_file($info_file) || !is_readable($info_file)) {
            error_log("No readable file $dir/info.txt");
            $this->dir = '';
            return;
        }
        $lines = file($info_file, FILE_IGNORE_NEW_LINES);
        if ($lines === false) {
            error_log("Failed to read file $dir/info.txt");
            $this->dir = '';
            return;
        }
        foreach ($lines as $line) {
            $this->parse_info_line($line);
        }
    }

    public function get_about_html()
    {
        $about_file = $this->dir . "/about.html";
        if (!is_file($about_file) || !is_readable($about_file)) {
            return false;
        }
        return file_get_contents($about_file);
    }

    public function ok()
    {
        return ($this->dir !== '');
    }

    public function get_file_size($file)
    {
        // This function returns the size of the file $file as a human-readable string.
        if (!is_safe_basename($file)) {
            error_log("Invalid filename for size lookup");
            return "error getting size";
        }
        $full_filename = $this->dir . "/" . $file;
        $size = @filesize($full_filename);
        if ($size === false) {
            error_log("Error getting size of file $full_filename");
            return "error getting size";
        }
        if ($size < 1024) {
            return $size . " bytes";
        }
        $units = array("KiB", "MiB", "GiB", "TiB", "PiB");
        $unit_index = -1;
        do {
            $size /= 1024;
            $unit_index++;
        } while ($size >= 1024 && $unit_index < count($units) - 1);
        $formatted_size = rtrim(rtrim(number_format($size, 1, '.', ''), '0'), '.');
        return $formatted_size . " " . $units[$unit_index];
    }

    private function parse_info_line($line)
    {
        // Split once on whitespace so spaces in the field value are preserved
        // and tab separators (e.g. SLR137 info.txt) are handled cleanly.
        $line = trim($line);
        if ($line === '') {
            return;
        }
        $strings = preg_split('/\s+/', $line, 2);
        if ($strings === false) {
            return;
        }
        $key = $strings[0];
        $value = isset($strings[1]) ? ltrim($strings[1]) : '';

        if ($key === 'summary:') {
            $this->summary = $value;
        } elseif ($key === 'name:') {
            $this->name = $value;
        } elseif ($key === 'category:') {
            $this->category = ucfirst($value);
        } elseif ($key === 'license:') {
            $this->license = $value;
        } elseif ($key === 'file:' || $key === 'alternate_url:') {
            $parts = preg_split('/\s+/', $value, 2);
            if ($parts !== false && $parts[0] !== '') {
                $entry = array($parts[0]);
                if (isset($parts[1]) && trim($parts[1]) !== '') {
                    $entry[] = ltrim($parts[1]);
                }
                if ($key === 'file:') {
                    $this->files[] = $entry;
                } else {
                    $this->alternate_urls[] = $entry;
                }
            }
        }
    }
}

function h($value)
{
    return htmlspecialchars((string)$value, ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8');
}

function is_valid_resource_id($id)
{
    return is_string($id) && preg_match('/^[1-9][0-9]{0,9}$/', $id) === 1;
}

function is_safe_basename($file)
{
    return is_string($file) && $file !== '' && $file !== '.' && $file !== '..'
        && strpbrk($file, "/\\") === false
        && preg_match('/[\\x00-\\x1F\\x7F]/', $file) !== 1;
}

function get_resource_mirror_urls($id, $file)
{
    $mirrors = array(
        'trmal' => 'https://openslr.trmal.net',
        'elda' => 'https://openslr.elda.org',
        'magicdata' => 'https://openslr.magicdatatech.com'
    );
    $host_mirrors = array(
        'openslr.trmal.net' => 'trmal',
        'resources.elda.org' => 'elda',
        'magicdatatech' => 'magicdata'
    );
    $hostname = gethostname();
    $primary_mirror = isset($host_mirrors[$hostname]) ? $host_mirrors[$hostname] : 'trmal';
    $path = '/resources/' . rawurlencode((string)$id) . '/' . rawurlencode((string)$file);
    $urls = array('primary' => $mirrors[$primary_mirror] . $path);
    foreach ($mirrors as $name => $base_url) {
        $urls[$name] = $base_url . $path;
    }
    return $urls;
}

function get_resource_id_list($root)
{
    // This function, given a root directory (e.g. /var/www/openslr/resources/),
    // returns a list of resource-ids, e.g. ('1', '2', '3', ... ), derived
    // from iterating over the directory, finding numeric subdirectories,
    // and sorting them.
    if (!is_dir($root) || !is_readable($root)) {
        error_log("Resource root directory is not readable: $root");
        return array();
    }
    try {
        $dir = new DirectoryIterator($root);
    } catch (UnexpectedValueException $e) {
        error_log("Failed to open resource directory $root: " . $e->getMessage());
        return array();
    }
    $id_list = array();
    foreach ($dir as $fileinfo) {
        if ($fileinfo->isDot() || !$fileinfo->isDir()) {
            continue;
        }
        $filename = $fileinfo->getFilename();
        if (is_valid_resource_id($filename)) {
            $id_list[] = intval($filename);
        }
    }
    sort($id_list, SORT_NUMERIC);
    return array_map('strval', $id_list);
}
