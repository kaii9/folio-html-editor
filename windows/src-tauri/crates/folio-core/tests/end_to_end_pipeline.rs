use folio_core::{
    HTMLHighlightPatcher, HtmlRoundTripper, ImageAssetHelper, ImageExportMath, LinkResolver,
    OutlineExtractor, ResolvedLink, SingleFileBundler, SnapshotTileRect, SourceLineIndex,
    SourceLocator, SourceRange, StyleBlockManager,
};
use percent_encoding::percent_decode_str;
use std::collections::BTreeMap;
use std::path::{Path, PathBuf};
use uuid::Uuid;

fn slice_utf16(text: &str, range: SourceRange) -> &str {
    let start = SourceLineIndex::utf16_offset_to_byte_index(text, range.location);
    let end = SourceLineIndex::utf16_offset_to_byte_index(text, range.end());
    &text[start..end]
}

fn find_utf16_range(text: &str, needle: &str) -> SourceRange {
    let byte_start = text.find(needle).expect("needle should exist");
    SourceLineIndex::byte_range_to_utf16(text, byte_start, byte_start + needle.len())
}

#[test]
fn test_visual_edit_script_round_trip_never_drops_body_scripts() {
    let original_html = r#"<!DOCTYPE html>
<html lang="zh-CN">
<head>
  <meta charset="utf-8">
  <title>测试脚本持久化</title>
</head>
<body>
  <h1 data-folio-ce="true">原主标题</h1>
  <p>这是正文内容。</p>
  <script>
    const a = 10;
    const b = 5;
    if (a > b && message.includes("Folio")) {
      console.log("Safe script preservation: " + (a > b));
    }
  </script>
  <p>结尾段落。</p>
</body>
</html>"#;

    let mut model = HtmlRoundTripper::decompose(original_html);
    assert!(!model.is_fragment);

    // 1. Build editable HTML (freezes <body> scripts to <template data-folio-script-id="...">)
    let (editable_html, script_map) = HtmlRoundTripper::build_editable_html(&model);
    assert!(editable_html.contains(r#"<template data-folio-script-id="s0"></template>"#));
    assert!(!editable_html.contains(r#"console.log("Safe script preservation"#));
    model.script_placeholders = script_map;

    // 2. Simulate visual edit: user edits heading, editor strips data-folio-ce but preserves data-folio-script-id
    let simulated_edited_body = r#"
<h1>新主标题（已完成修改）</h1>
<p>这是正文内容。</p>
<template data-folio-script-id="s0"></template>
<p>结尾段落。</p>
"#;

    // 3. Normalization pipeline: unfreeze scripts using script_map + clean artifacts + recompose
    let unfrozen =
        HtmlRoundTripper::unfreeze_scripts(simulated_edited_body, &model.script_placeholders);
    let clean_body = HtmlRoundTripper::clean_editor_artifacts(&unfrozen);
    let recomposed = HtmlRoundTripper::recompose(&model, &clean_body);

    // 4. Assert: Original script code (including 'a > b' and JS strings) preserved verbatim
    assert!(recomposed.contains("新主标题（已完成修改）"));
    assert!(!recomposed.contains("原主标题"));
    assert!(!recomposed.contains("<template data-folio-script-id"));
    assert!(!recomposed.contains("data-folio-ce"));
    assert!(recomposed.contains("const a = 10;"));
    assert!(recomposed.contains("const b = 5;"));
    assert!(recomposed.contains(r#"if (a > b && message.includes("Folio")) {"#));
    assert!(recomposed.contains(r#"console.log("Safe script preservation: " + (a > b));"#));
}

#[test]
fn test_complex_html_full_toolchain_pipeline() {
    let complex_html = r##"<!DOCTYPE html>
<html lang="zh-CN">
<head>
  <meta charset="utf-8">
  <title>分布式系统架构设计总结</title>
  <style id="theme-vars">
    :root {
      --main-color: #007aff;
      --font-size: 16px;
    }
  </style>
  <style id="custom-layout">
    .container { max-width: 960px; margin: 0 auto; }
    .highlight-box { border-left: 4px solid var(--main-color); }
  </style>
</head>
<body>
  <h1 id="main-title">分布式系统架构设计总结</h1>
  <p class="intro">本文档汇总高并发场景下的核心架构设计方案。</p>
  <h2 id="chap-1">1. 核心理论与一致性协议</h2>
  <p>深入分析 Raft 与 Paxos 协议在工业界的应用。</p>
  <h3 id="raft-detail">1.1 Raft 领导者选举</h3>
  <p>领导者选举心跳超时与随机化选举时钟机制。</p>
  <h3 id="paxos-detail">1.2 Paxos 算法细节</h3>
  <p>两阶段提交与多数派决议机制。</p>
  <h2 id="chap-2">2. 性能评估与基准测试</h2>
  <p>基准测试吞吐量达到 100K QPS。</p>
  <table class="benchmark-table">
    <thead><tr><th>指标</th><th>数值</th></tr></thead>
    <tbody><tr><td>QPS</td><td>125,000</td></tr></tbody>
  </table>
  <pre><code class="language-go">func BenchmarkRaft(b *testing.B) {
      if count > 0 { b.Log("Ready") }
  }</code></pre>
  <p>参考相关文档：<a href="file:///Users/kai/Downloads/Project/%E6%9E%B6%E6%9E%84%E8%AE%BE%E8%AE%A1/docs/%E5%88%86%E5%B8%83%E5%BC%8F%E8%AE%BE%E8%AE%A1.md">架构设计指南</a>，以及本地笔记 <a href="./notes/readme.md">阅读笔记</a> 与章节跳转 <a href="#chap-1">第一章</a>。</p>
  <script>
    const chartData = [10, 20, 35, 50];
    console.log("Chart points count:", chartData.length);
  </script>
</body>
</html>"##;

    // 1. HtmlRoundTripper decompose + recompose: Lossless round trip
    let model = HtmlRoundTripper::decompose(complex_html);
    assert!(!model.is_fragment);
    let recomposed = HtmlRoundTripper::recompose(&model, &model.body_inner_html);
    assert_eq!(recomposed, complex_html);

    // 2. OutlineExtractor::extract: Accurately extracts all heading levels
    let outline = OutlineExtractor::extract(complex_html);
    assert_eq!(outline.len(), 5);
    assert!(
        outline[0].title == "分布式系统架构设计总结"
            && outline[0].level == 1
            && outline[0].id == "main-title"
    );
    assert!(
        outline[1].title == "1. 核心理论与一致性协议"
            && outline[1].level == 2
            && outline[1].id == "chap-1"
    );
    assert!(
        outline[2].title == "1.1 Raft 领导者选举"
            && outline[2].level == 3
            && outline[2].id == "raft-detail"
    );
    assert!(
        outline[3].title == "1.2 Paxos 算法细节"
            && outline[3].level == 3
            && outline[3].id == "paxos-detail"
    );
    assert!(
        outline[4].title == "2. 性能评估与基准测试"
            && outline[4].level == 2
            && outline[4].id == "chap-2"
    );

    // 3. StyleBlockManager: Root variables and class rule updates
    let root_vars = StyleBlockManager::extract_root_variables(&model.head_section);
    assert!(root_vars
        .iter()
        .any(|v| v.name == "--main-color" && v.value == "#007aff"));
    assert!(root_vars
        .iter()
        .any(|v| v.name == "--font-size" && v.value == "16px"));

    let updated_head1 =
        StyleBlockManager::update_root_variable(&model.head_section, "--main-color", "#34c759");
    assert!(updated_head1.contains("--main-color: #34c759;"));
    assert!(!updated_head1.contains("--main-color: #007aff;"));
    assert!(updated_head1.contains("--font-size: 16px;"));

    let mut decls = BTreeMap::new();
    decls.insert("border-collapse".to_string(), "collapse".to_string());
    decls.insert("width".to_string(), "100%".to_string());
    let updated_head2 =
        StyleBlockManager::upsert_class_rule(&updated_head1, "benchmark-table", &decls);
    assert!(updated_head2.contains(".benchmark-table {"));
    assert!(updated_head2.contains("border-collapse: collapse;"));
    assert!(updated_head2.contains("width: 100%;"));

    // 4. LinkResolver::resolve: Percent-encoded file://, relative path, and anchor
    let doc_path = Path::new("/Users/kai/Downloads/Project/index.html");

    let link1 = "file:///Users/kai/Downloads/Project/%E6%9E%B6%E6%9E%84%E8%AE%BE%E8%AE%A1/docs/%E5%88%86%E5%B8%83%E5%BC%8F%E8%AE%BE%E8%AE%A1.md";
    let res1 = LinkResolver::resolve(link1, Some(doc_path));
    assert_eq!(
        res1,
        ResolvedLink::LocalFile(PathBuf::from(
            "/Users/kai/Downloads/Project/架构设计/docs/分布式设计.md"
        ))
    );

    let link2 = "./notes/readme.md";
    let res2 = LinkResolver::resolve(link2, Some(doc_path));
    assert_eq!(
        res2,
        ResolvedLink::LocalFile(PathBuf::from("/Users/kai/Downloads/Project/notes/readme.md"))
    );

    let link3 = "#chap-1";
    let res3 = LinkResolver::resolve(link3, Some(doc_path));
    assert_eq!(res3, ResolvedLink::InPageAnchor("chap-1".to_string()));

    // 5. HTMLHighlightPatcher: Apply and remove highlight without breaking script/style
    let hl_html = HTMLHighlightPatcher::apply_highlight_with_options(
        complex_html,
        "高并发",
        "本文档汇总",
        "场景下的核心架构",
        HTMLHighlightPatcher::DEFAULT_COLOR,
        None,
    )
    .expect("highlight should apply");
    assert!(hl_html.contains(
        r#"<mark style="background: rgba(250, 204, 21, 0.35); border-radius: 3px; padding: 0 2px;">高并发</mark>"#
    ));
    assert!(hl_html.contains("<script>\n    const chartData = [10, 20, 35, 50];"));

    let unhighlighted = HTMLHighlightPatcher::remove_highlight_by_context(
        &hl_html,
        "高并发",
        "本文档汇总",
        "场景下的核心架构",
    )
    .expect("highlight should remove");
    assert_eq!(unhighlighted, complex_html);

    // 6. SourceLocator::find_range: Locate by element ID and text snippet
    let range_by_id = SourceLocator::find_range(
        complex_html,
        "h2",
        Some("chap-1"),
        &[],
        None,
        None,
        None,
    )
    .expect("range by id");
    assert!(slice_utf16(complex_html, range_by_id)
        .contains(r#"<h2 id="chap-1">1. 核心理论与一致性协议</h2>"#));

    let range_by_snippet = SourceLocator::find_range(
        complex_html,
        "p",
        None,
        &[],
        None,
        Some("深入分析 Raft 与 Paxos"),
        None,
    )
    .expect("range by snippet");
    assert!(slice_utf16(complex_html, range_by_snippet)
        .contains("<p>深入分析 Raft 与 Paxos 协议在工业界的应用。</p>"));
}

#[test]
fn test_relative_path_security_boundary_logic() {
    let base_dir = "/Users/kai/docs";
    let doc_index = Path::new("/Users/kai/docs/index.html");
    let base_prefix = format!("{base_dir}/");

    let is_within_base = |resolved: &Path| -> bool {
        let s = resolved.to_string_lossy();
        s == base_dir || s.starts_with(&base_prefix)
    };

    // 1. Equal to base directory
    assert!(is_within_base(Path::new(base_dir)));

    // 2. Allowed child file inside base directory
    let ResolvedLink::LocalFile(child_asset) = LinkResolver::resolve("assets/图片.png", Some(doc_index)) else {
        panic!("expected LocalFile");
    };
    assert!(is_within_base(&child_asset));
    assert_eq!(child_asset, PathBuf::from("/Users/kai/docs/assets/图片.png"));

    // 3. Similar prefix attack: /Users/kai/docs-secret/a.png must be forbidden
    let sibling_attack = Path::new("/Users/kai/docs-secret/a.png");
    assert!(!is_within_base(sibling_attack));

    // 4. Directory traversal attack escaping base_dir
    let ResolvedLink::LocalFile(traversal_attack) =
        LinkResolver::resolve("../docs-secret/a.png", Some(doc_index))
    else {
        panic!("expected LocalFile");
    };
    assert!(!is_within_base(&traversal_attack));

    // 5. Percent-encoded Chinese relative path decoding and validation
    let percent_encoded = "assets/%E5%9B%BE%E7%89%87.png";
    let decoded_rel = percent_decode_str(percent_encoded)
        .decode_utf8_lossy()
        .into_owned();
    assert_eq!(decoded_rel, "assets/图片.png");
    let ResolvedLink::LocalFile(resolved_decoded) =
        LinkResolver::resolve(percent_encoded, Some(doc_index))
    else {
        panic!("expected LocalFile");
    };
    assert!(is_within_base(&resolved_decoded));
    assert_eq!(
        resolved_decoded,
        PathBuf::from("/Users/kai/docs/assets/图片.png")
    );
}

#[test]
fn test_crlf_document_round_trip() {
    let crlf_html = "<!DOCTYPE html>\r\n<html>\r\n<head>\r\n  <title>CRLF 测试</title>\r\n</head>\r\n<body>\r\n  <h1>标题行</h1>\r\n  <p>内容段落 1</p>\r\n  <p>内容段落 2</p>\r\n</body>\r\n</html>\r\n";

    let model = HtmlRoundTripper::decompose(crlf_html);
    let recomposed = HtmlRoundTripper::recompose(&model, &model.body_inner_html);
    assert_eq!(recomposed, crlf_html);
}

#[test]
fn test_p0_and_p1_core_pipeline_integration() {
    // 1. HTMLHighlightPatcher: apply_highlight_with_options -> extract_annotations -> update_highlight_note -> remove_highlight_at
    let initial_body = "<p>现代分布式系统需要强一致性存储。</p><p>第二段落说明。</p>";
    let highlighted_body = HTMLHighlightPatcher::apply_highlight_with_options(
        initial_body,
        "强一致性",
        "系统需要",
        "存储。",
        "rgba(250, 204, 21, 0.35)",
        Some("核心考点"),
    )
    .expect("highlighted body");
    assert!(highlighted_body.contains(
        r#"<mark style="background: rgba(250, 204, 21, 0.35); border-radius: 3px; padding: 0 2px;" data-note="核心考点">强一致性</mark>"#
    ));

    let initial_annotations = HTMLHighlightPatcher::extract_annotations(&highlighted_body);
    assert_eq!(initial_annotations.len(), 1);
    assert_eq!(initial_annotations[0].text, "强一致性");
    assert_eq!(initial_annotations[0].note.as_deref(), Some("核心考点"));
    assert_eq!(initial_annotations[0].index, 0);

    let note_updated =
        HTMLHighlightPatcher::update_highlight_note(&highlighted_body, 0, Some("更新后的笔记"))
            .expect("updated note");
    assert!(note_updated.contains(r#"data-note="更新后的笔记""#));

    let updated_annotations = HTMLHighlightPatcher::extract_annotations(&note_updated);
    assert_eq!(updated_annotations.len(), 1);
    assert_eq!(
        updated_annotations[0].note.as_deref(),
        Some("更新后的笔记")
    );

    let removed_body =
        HTMLHighlightPatcher::remove_highlight_at(&note_updated, 0).expect("removed body");
    assert_eq!(removed_body, initial_body);

    // 2. SourceLocator: extract_element_hint -> find_range round trip
    let sample_html = r#"<!DOCTYPE html>
<html>
<head><title>定位测试</title></head>
<body>
  <div id="container" class="layout-main">
    <a href="https://example.com" class="btn primary">点击跳转</a>
    <p id="target-p" class="desc highlight">源码反向定位精准测试内容</p>
  </div>
</body>
</html>"#;
    let match_range = find_utf16_range(sample_html, "反向定位精准");

    let valid_hint = SourceLocator::extract_element_hint(sample_html, match_range.location)
        .expect("element hint");
    assert_eq!(valid_hint.tag, "p");
    assert_eq!(valid_hint.element_id.as_deref(), Some("target-p"));
    assert!(valid_hint.classes.iter().any(|c| c == "desc"));
    assert!(valid_hint.classes.iter().any(|c| c == "highlight"));
    assert!(valid_hint
        .text_snippet
        .as_deref()
        .is_some_and(|s| s.contains("反向定位精准")));

    let located_range = SourceLocator::find_range(
        sample_html,
        &valid_hint.tag,
        valid_hint.element_id.as_deref(),
        &valid_hint.classes,
        valid_hint.href.as_deref(),
        valid_hint.text_snippet.as_deref(),
        None,
    )
    .expect("located range");
    assert_eq!(located_range, valid_hint.source_range);
    assert_eq!(
        slice_utf16(sample_html, located_range),
        r#"<p id="target-p" class="desc highlight">源码反向定位精准测试内容</p>"#
    );

    // 3. ImageAssetHelper & SingleFileBundler: Real temporary directory asset inlining
    let temp_dir = std::env::temp_dir().join(format!("FolioE2ETest_{}", Uuid::new_v4()));
    std::fs::create_dir_all(&temp_dir).expect("create temp dir");

    let img_data: [u8; 8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
    std::fs::write(temp_dir.join("sample.png"), img_data).expect("write sample.png");

    let data_uri =
        ImageAssetHelper::build_data_uri(ImageAssetHelper::mime_type_for_extension("png"), &img_data);
    assert!(data_uri.starts_with("data:image/png;base64,"));

    let css_text = "body { background: #fff; } .highlight { color: red; }";
    std::fs::write(temp_dir.join("style.css"), css_text).expect("write style.css");

    let js_text = "console.log('inlined script');";
    std::fs::write(temp_dir.join("app.js"), js_text).expect("write app.js");

    let html_to_bundle = r#"<!DOCTYPE html>
<html>
<head>
  <link rel="stylesheet" href="style.css">
  <script src="app.js"></script>
</head>
<body>
  <img src="sample.png" alt="测试">
  <img src="https://example.com/remote.png" alt="远程">
</body>
</html>"#;

    let bundle_report = SingleFileBundler::bundle(html_to_bundle, Some(&temp_dir));
    let _ = std::fs::remove_dir_all(&temp_dir);

    assert_eq!(bundle_report.inlined_css_count, 1);
    assert_eq!(bundle_report.inlined_js_count, 1);
    assert_eq!(bundle_report.inlined_image_count, 1);
    assert_eq!(bundle_report.skipped_remote_count, 1);
    assert!(bundle_report.missing_resources.is_empty());
    assert!(bundle_report
        .bundled_html
        .contains(r#"<style data-bundled-from="style.css">"#));
    assert!(bundle_report
        .bundled_html
        .contains("body { background: #fff; }"));
    assert!(bundle_report
        .bundled_html
        .contains(r#"<script data-bundled-from="app.js">"#));
    assert!(bundle_report
        .bundled_html
        .contains("console.log('inlined script');"));
    assert!(bundle_report
        .bundled_html
        .contains("data:image/png;base64,"));
    assert!(bundle_report
        .bundled_html
        .contains("https://example.com/remote.png"));

    // 4. ImageExportMath: clamped_scale and compute_vertical_tiles full coverage
    assert_eq!(ImageExportMath::clamped_scale(0.5), 1.0);
    assert_eq!(ImageExportMath::clamped_scale(2.5), 2.5);
    assert_eq!(ImageExportMath::clamped_scale(5.0), 3.0);
    assert_eq!(ImageExportMath::clamped_scale(f64::NAN), 2.0);

    let tiles = ImageExportMath::compute_vertical_tiles(
        800.0,
        4500.0,
        2000.0,
        2000.0,
        ImageExportMath::DEFAULT_MAX_TOTAL_HEIGHT,
    );
    assert_eq!(tiles.len(), 3);
    assert_eq!(
        tiles[0],
        SnapshotTileRect {
            x: 0.0,
            y: 0.0,
            width: 800.0,
            height: 2000.0
        }
    );
    assert_eq!(
        tiles[1],
        SnapshotTileRect {
            x: 0.0,
            y: 2000.0,
            width: 800.0,
            height: 2000.0
        }
    );
    assert_eq!(
        tiles[2],
        SnapshotTileRect {
            x: 0.0,
            y: 4000.0,
            width: 800.0,
            height: 500.0
        }
    );
    let total_tile_height: f64 = tiles.iter().map(|t| t.height).sum();
    assert_eq!(total_tile_height, 4500.0);
}
