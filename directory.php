<?php
require_once __DIR__ . '/include/resource.php';
$resource = null;
$id = $_GET['id'] ?? '';
$valid_id = is_valid_resource_id($id);
$ok = $valid_id;
if ($ok) {
    $resource_dir = __DIR__ . "/resources/" . $id;
    $resource = new Resource($resource_dir);
    $ok = $resource->ok();
}
if (!$valid_id) {
    http_response_code(400);
} elseif (!$ok) {
    http_response_code(404);
}
$page_title = $ok && $resource instanceof Resource ? $resource->name : 'openslr.org';
$nav_items = array(
        array('label' => 'Home', 'href' => '/index.html', 'class' => 'topButtons'),
        array('label' => 'Resources', 'href' => '/resources.php', 'class' => 'topButtons')
);
$show_contact_info = false;
require_once __DIR__ . '/include/header.php';
render_page_header($page_title, $nav_items, $show_contact_info);
?>

<?php
if (!$valid_id) {
    print "<h2> Badly formatted resource </h2>\n";
} elseif (!$ok) {
    print "<h2> Resource not found: " . h($id) . " </h2>\n";
}
if ($ok && $resource instanceof Resource) {
    print "<h2 class=\"slrStyle\"> " . h($resource->name) . " </h2>\n";
    print "<p class=\"resource\"> <b>Identifier:</b> SLR" . h($resource->id) . " </p>\n";
    print "<p class=\"resource\"> <b>Summary:</b> " . h($resource->summary) . " </p>\n";
    print "<p class=\"resource\"> <b>Category:</b> " . h($resource->category) . " </p>\n";
    print "<p class=\"resource\"> <b>License:</b> " . h($resource->license) . " </p>\n";
    if (count($resource->files) >= 1) {
        print "<p class=\"resource\"> <b>Downloads (use a mirror closer to you):</b> <br>\n";
        foreach ($resource->files as $f_array) {
            $file = $f_array[0];
            if (!is_safe_basename($file)) {
                continue;
            }
            $size = $resource->get_file_size($file);
            $comment = (count($f_array) > 1 ? $f_array[1] : '');
            $escaped_file = h($file);
            $escaped_size = h($size);
            $escaped_comment = h($comment);
            $mirror_urls = get_resource_mirror_urls($resource->id, $file);
            $file_url = $mirror_urls['primary'];
            print "<a href=\"" . h($file_url) . "\"> $escaped_file </a> [$escaped_size] &nbsp; ($escaped_comment) &nbsp;  Mirrors: \n";
            foreach (array(
                             array('url' => $mirror_urls['trmal'], 'label' => '[EU]'),
                             array('url' => $mirror_urls['elda'], 'label' => '[EU]'),
                             array('url' => $mirror_urls['magicdata'], 'label' => '[CN]')
                     ) as $mirror) {
                print "<a href=\"" . h($mirror['url']) . "\"> " . h($mirror['label']) . " </a> &nbsp;\n";
            }
            print "<br>";
        }
        print '<br></p>';
    }
    print "<p class=\"resource\"><b>About this resource:</b></p>";
    $about = $resource->get_about_html();
    if ($about !== false) {
        print '<div id="about">';
        print $about; // dump out the html from $resource_dir/about.html
        print '</div>';
    }

    if (count($resource->alternate_urls) == 1) {
        $u_array = $resource->alternate_urls[0]; // array of size 0 or 1.
        $url = $u_array[0];
        $comment = (count($u_array) > 1 ? $u_array[1] : '');
        $escaped_url = h($url);
        $escaped_comment = h($comment);
        if (preg_match('/\\Ahttps?:\\/\\//i', $url) === 1) {
            print "<p class=\"resource\"> <b>External URL:</b> <a href=\"$escaped_url\"> $escaped_url </a> &nbsp; $escaped_comment </p> \n";
        } else {
            print "<p class=\"resource\"> <b>External URL:</b> $escaped_url &nbsp; $escaped_comment </p> \n";
        }
    } elseif (count($resource->alternate_urls) > 1) {
        print "<p class=\"resource\"> <b>External URLs:</b> <br/>";
        foreach ($resource->alternate_urls as $u_array) {
            $url = $u_array[0];
            $comment = (count($u_array) > 1 ? $u_array[1] : '');
            $escaped_url = h($url);
            $escaped_comment = h($comment);
            if (preg_match('/\\Ahttps?:\\/\\//i', $url) === 1) {
                print "<a href=\"$escaped_url\"> $escaped_url </a> &nbsp; ($escaped_comment) <br/> \n";
            } else {
                print "$escaped_url &nbsp; ($escaped_comment) <br/> \n";
            }
        }
        print "</p>";
    }
} ?>

<?php
require_once __DIR__ . '/include/footer.php';
render_page_footer();
?>
