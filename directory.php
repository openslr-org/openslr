<?php
require_once $_SERVER['DOCUMENT_ROOT'] . '/include/resource.php';
$resource = null;
$id = $_GET['id'] ?? '';
$ok = is_string($id) && preg_match('/^[0-9]+$/', $id) === 1;
if ($ok) {
    $resource_dir = dirname(__FILE__) . "/resources/" . $id;
    $resource = new Resource($resource_dir);
    $ok = $resource->ok();
}
?>

<!DOCTYPE html>
<html lang="en">
<head>
    <meta name="description" content="Open Speech and Language Resources."/>
    <meta charset="UTF-8">
    <link rel="icon" type="image/png" href="/openslr_ico.png"/>
    <link rel="stylesheet" type="text/css" href="/style.css"/>
    <title><?php echo $ok && $resource instanceof Resource ? htmlspecialchars($resource->name, ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8') : 'openslr.org'; ?></title>

</head>
<body>
<div class="container">
    <div id="centeredContainer">
        <div id="headerBar">
            <div id="headerLeft">
                <img id="logoImage" src="/openslr.png" alt="OpenSLR">
            </div>
            <div id="headerRight"><h2 class="slrStyle">Open Speech and Language Resources</h2></div>
        </div>
        <hr/>
        <div id="topBar">
            <a class="topButtons" href="/index.html">Home</a>
            <a class="topButtons" href="/resources.php">Resources</a>
        </div>
        <hr/>
        <div id="rightCol">
            <div class="contact_info">
                <?php
                // <div class ="contactTitle">Contact</div>
                // <a href="mailto:jtrmal@gmail.com"> jtrmal@gmail.com </a>  <br/>
                // (Jan "Yenda" Trmal) <br/>
                ?>

            </div>
        </div>
        <div id="mainContent">

                <?php
                if (!is_string($id) || preg_match('/^[0-9]+$/', $id) !== 1) {
                    print "<h2> Badly formatted resource </h2>\n";
                } elseif (!$ok) {
                    print "<h2> Resource not found: $id </h2>\n";
                }
                if ($ok && $resource instanceof Resource) {
                    print "<h2 class=\"slrStyle\"> " . htmlspecialchars($resource->name, ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8') . " </h2>\n";
                    print "<p class=\"resource\"> <b>Identifier:</b> SLR" . htmlspecialchars($resource->id, ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8') . " </p>\n";
                    print "<p class=\"resource\"> <b>Summary:</b> " . htmlspecialchars($resource->summary, ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8') . " </p>\n";
                    print "<p class=\"resource\"> <b>Category:</b> " . htmlspecialchars($resource->category, ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8') . " </p>\n";
                    print "<p class=\"resource\"> <b>License:</b> " . htmlspecialchars($resource->license, ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8') . " </p>\n";
                    if (count($resource->files) >= 1) {
                        print "<p class=\"resource\"> <b>Downloads (use a mirror closer to you):</b> <br>\n";
                        foreach ($resource->files as $f_array) {
                            $file = $f_array[0];
                            if (!is_string($file) || $file === '' || $file === '.' || $file === '..' || strpbrk($file, "/\\") !== false || preg_match('/[\\x00-\\x1F\\x7F]/', $file) === 1) {
                                continue;
                            }
                            $size = $resource->get_file_size($file);
                            $comment = (count($f_array) > 1 ? $f_array[1] : '');
                            $escaped_file = htmlspecialchars($file, ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8');
                            $escaped_size = htmlspecialchars($size, ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8');
                            $escaped_comment = htmlspecialchars($comment, ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8');
                            $hostname = gethostname();
                            if ($hostname == "magicdatatech") {
                                $file_url = "https://openslr.magicdatatech.com/resources/$id/" . rawurlencode($file);
                            } elseif ($hostname == "resources.elda.org") {
                                $file_url = "https://openslr.elda.org/resources/$id/" . rawurlencode($file);
                            } elseif ($hostname == "openslr.trmal.net") {
                                $file_url = "https://openslr.trmal.net/resources/$id/" . rawurlencode($file);
                            } else {
                                $file_url = "https://openslr.trmal.net/resources/$id/" . rawurlencode($file);
                            }
                            print "<a href=\"" . htmlspecialchars($file_url, ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8') . "\"> $escaped_file </a> [$escaped_size] &nbsp; ($escaped_comment) &nbsp;  Mirrors: \n";
                            $file_url = "https://openslr.trmal.net/resources/$id/" . rawurlencode($file);
                            print "<a href=\"" . htmlspecialchars($file_url, ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8') . "\"> [EU] </a> &nbsp;\n";
                            $file_url = "https://openslr.elda.org/resources/$id/" . rawurlencode($file);
                            print "<a href=\"" . htmlspecialchars($file_url, ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8') . "\"> [EU] </a> &nbsp;\n";
                            $file_url = "https://openslr.magicdatatech.com/resources/$id/" . rawurlencode($file);
                            print "<a href=\"" . htmlspecialchars($file_url, ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8') . "\"> [CN] </a> &nbsp;\n";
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
                        $escaped_url = htmlspecialchars($url, ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8');
                        $escaped_comment = htmlspecialchars($comment, ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8');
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
                            $escaped_url = htmlspecialchars($url, ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8');
                            $escaped_comment = htmlspecialchars($comment, ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8');
                            if (preg_match('/\\Ahttps?:\\/\\//i', $url) === 1) {
                                print "<a href=\"$escaped_url\"> $escaped_url </a> &nbsp; ($escaped_comment) <br/> \n";
                            } else {
                                print "$escaped_url &nbsp; ($escaped_comment) <br/> \n";
                            }
                        }
                        print "</p>";
                    }
                } ?>

        </div>
        <div style="clear: both"></div>

        <div id="footer">
            <p>
                <a href="https://jigsaw.w3.org/css-validator/check/referer">
                    <img style="border:0;width:88px;height:31px"
                         src="https://jigsaw.w3.org/css-validator/images/vcss-blue"
                         alt="Valid CSS!"/>
                </a>
            </p>
        </div>
    </div>
</div>
</body>
</html>

