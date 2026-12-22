<?php
function render_page_header($page_title, $nav_items, $show_contact_info)
{
?>
<!DOCTYPE html>
<html lang="en">
<head>
    <meta name="description" content="Open Speech and Language Resources."/>
    <meta charset="UTF-8">
    <link rel="icon" type="image/png" href="/openslr_ico.png"/>
    <link rel="stylesheet" type="text/css" href="/style.css"/>
    <title><?php echo h($page_title); ?></title>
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
            <?php foreach ($nav_items as $nav_item) { ?>
                <a class="<?php echo h($nav_item['class']); ?>"
                   href="<?php echo h($nav_item['href']); ?>"><?php echo h($nav_item['label']); ?></a>
            <?php } ?>
        </div>
        <hr/>
        <div id="rightCol">
            <div class="contact_info">
                <?php if ($show_contact_info) { ?>
                    <div class="contactTitle">Contact</div>
                    <a href="mailto:jtrmal@gmail.com"> jtrmal@gmail.com </a> <br/>
                    (Jan "Yenda" Trmal) <br/>
                <?php } ?>
            </div>
        </div>
        <div id="mainContent">
            <?php
            }
            ?>
