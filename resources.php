<?php
require_once __DIR__ . '/include/resource.php';
$page_title = 'Resources — openslr.org';
$nav_items = array(
        array('label' => 'Home', 'href' => '/index.html', 'class' => 'topButtons'),
        array('label' => 'Resources', 'href' => '/resources.php', 'class' => 'myTopButton'),
        array('label' => 'Contribute', 'href' => '/contributions.html', 'class' => 'topButtons')
);
$show_contact_info = true;
require_once __DIR__ . '/include/header.php';
render_page_header($page_title, $nav_items, $show_contact_info);
?>

<h3 class="slrStyle"> Resources </h3>

<table id="resourceTable">
    <tr>
        <th> Resource</th>
        <th> Name</th>
        <th> Category</th>
        <th> Summary</th>
    </tr>

    <?php
    $root = __DIR__ . "/resources/";
    $id_list = get_resource_id_list($root);
    // $dir = new DirectoryIterator($root);
    foreach ($id_list as $filename) {
        $resource_dir = $root . $filename;
        $resource = new Resource($resource_dir);
        if ($resource->ok()) {
            print "<tr>";
            $escaped_id = h($resource->id);
            $escaped_name = h($resource->name);
            $escaped_category = h($resource->category);
            $escaped_summary = h($resource->summary);
            print "<td> <a href=\"/$escaped_id/\"> SLR$escaped_id </a> </td> ";
            print "<td> $escaped_name </td> <td> $escaped_category </td> <td> $escaped_summary </td>\n";
            print "</tr>";
        }
    }
    ?>
</table>


<?php
require_once __DIR__ . '/include/footer.php';
render_page_footer();
?>
