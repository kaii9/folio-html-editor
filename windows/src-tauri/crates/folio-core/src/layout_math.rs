use crate::localization::FolioL10n;
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum WorkspaceLayoutMode {
    Source,
    Split,
    Read,
}

impl WorkspaceLayoutMode {
    pub fn all_cases() -> [Self; 3] {
        [Self::Source, Self::Split, Self::Read]
    }

    pub fn id(&self) -> &'static str {
        match self {
            Self::Source => "source",
            Self::Split => "split",
            Self::Read => "read",
        }
    }

    pub fn title(&self) -> String {
        match self {
            Self::Source => FolioL10n::text("源码", "Source"),
            Self::Split => FolioL10n::text("分屏", "Split"),
            Self::Read => FolioL10n::text("阅读", "Read"),
        }
    }

    pub fn symbol_name(&self) -> &'static str {
        match self {
            Self::Source => "chevron.left.forwardslash.chevron.right",
            Self::Split => "rectangle.split.2x1",
            Self::Read => "book",
        }
    }

    pub fn shortcut_hint(&self) -> &'static str {
        match self {
            Self::Source => "⌘1",
            Self::Split => "⌘2",
            Self::Read => "⌘3",
        }
    }

    pub fn shortcut_hint_windows(&self) -> &'static str {
        match self {
            Self::Source => "Ctrl+1",
            Self::Split => "Ctrl+2",
            Self::Read => "Ctrl+3",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PaneWidthPlan {
    pub left_width: f64,
    pub right_width: f64,
    pub stable_source_width: f64,
    pub stable_canvas_width: f64,
}

pub struct SplitLayoutMath;

impl SplitLayoutMath {
    pub const DEFAULT_RATIO: f64 = 0.46;
    pub const MIN_PANE_WIDTH: f64 = 260.0;

    /// 将比例限制在两栏均不小于 MIN_PANE_WIDTH 的合法范围；当可用宽度 < MIN_PANE_WIDTH * 2 时兜底限制在 [0.25, 0.75]
    pub fn clamp_ratio(ratio: f64, available_width: f64) -> f64 {
        if !available_width.is_finite() || available_width <= 0.0 {
            return Self::DEFAULT_RATIO;
        }
        let safe_ratio = if ratio.is_finite() {
            ratio
        } else {
            Self::DEFAULT_RATIO
        };
        let double_min_pane = Self::MIN_PANE_WIDTH * 2.0;
        if available_width >= double_min_pane {
            let min_ratio = Self::MIN_PANE_WIDTH / available_width;
            let max_ratio = 1.0 - min_ratio;
            safe_ratio.clamp(min_ratio, max_ratio)
        } else {
            safe_ratio.clamp(0.25, 0.75)
        }
    }

    /// 基于拖动起始比例、水平位移 delta_x 与可用总宽度计算新的合法比例
    pub fn ratio_from_drag(start_ratio: f64, delta_x: f64, available_width: f64) -> f64 {
        if !available_width.is_finite() || available_width <= 0.0 {
            return Self::clamp_ratio(start_ratio, available_width);
        }
        let delta_ratio = if delta_x.is_finite() {
            delta_x / available_width
        } else {
            0.0
        };
        Self::clamp_ratio(start_ratio + delta_ratio, available_width)
    }

    pub fn pane_width_plan(
        layout_mode: WorkspaceLayoutMode,
        settled_canvas_mode: WorkspaceLayoutMode,
        settled_source_mode: Option<WorkspaceLayoutMode>,
        split_ratio: f64,
        total_width: f64,
        is_dragging: bool,
    ) -> PaneWidthPlan {
        let clamped = Self::clamp_ratio(split_ratio, total_width);
        let split_left = (total_width * clamped).max(280.0);
        let split_right = (total_width - split_left - 1.0).max(280.0);
        let full_width = total_width.max(280.0);

        let (left_width, right_width) = match layout_mode {
            WorkspaceLayoutMode::Source => (total_width, 0.0),
            WorkspaceLayoutMode::Split => {
                let lw = total_width * clamped;
                (lw, (total_width - lw - 1.0).max(0.0))
            }
            WorkspaceLayoutMode::Read => (0.0, total_width),
        };

        let effective_source_mode = settled_source_mode.unwrap_or(
            if layout_mode == WorkspaceLayoutMode::Source {
                WorkspaceLayoutMode::Source
            } else {
                WorkspaceLayoutMode::Split
            },
        );

        let stable_source_width = match layout_mode {
            WorkspaceLayoutMode::Source => full_width,
            WorkspaceLayoutMode::Split => {
                if is_dragging {
                    split_left
                } else if effective_source_mode == WorkspaceLayoutMode::Source {
                    full_width
                } else {
                    split_left
                }
            }
            WorkspaceLayoutMode::Read => {
                if effective_source_mode == WorkspaceLayoutMode::Source {
                    full_width
                } else {
                    split_left
                }
            }
        };

        let stable_canvas_width = match layout_mode {
            WorkspaceLayoutMode::Read => full_width,
            WorkspaceLayoutMode::Split => {
                if is_dragging {
                    split_right
                } else if settled_canvas_mode == WorkspaceLayoutMode::Read {
                    full_width
                } else {
                    split_right
                }
            }
            WorkspaceLayoutMode::Source => {
                if settled_canvas_mode == WorkspaceLayoutMode::Split {
                    split_right
                } else {
                    full_width
                }
            }
        };

        PaneWidthPlan {
            left_width,
            right_width,
            stable_source_width,
            stable_canvas_width,
        }
    }
}

pub struct ZoomMath;

impl ZoomMath {
    pub const DEFAULT_ZOOM: f64 = 1.0;
    pub const MIN_ZOOM: f64 = 0.5;
    pub const MAX_ZOOM: f64 = 2.0;
    pub const STEP: f64 = 0.1;

    /// 向上递增 10%，消除浮点误差（上限 2.0）
    pub fn step_up(zoom: f64) -> f64 {
        if !zoom.is_finite() {
            return Self::DEFAULT_ZOOM;
        }
        let rounded = (zoom * 10.0).round();
        let next = (rounded + 1.0) / 10.0;
        next.clamp(Self::MIN_ZOOM, Self::MAX_ZOOM)
    }

    /// 向下递减 10%，消除浮点误差（下限 0.5）
    pub fn step_down(zoom: f64) -> f64 {
        if !zoom.is_finite() {
            return Self::DEFAULT_ZOOM;
        }
        let rounded = (zoom * 10.0).round();
        let prev = (rounded - 1.0) / 10.0;
        prev.clamp(Self::MIN_ZOOM, Self::MAX_ZOOM)
    }

    /// 格式化百分比（如 "100%"、"110%"）
    pub fn percentage_string(zoom: f64) -> String {
        if !zoom.is_finite() {
            return format!("{}%", (Self::DEFAULT_ZOOM * 100.0).round() as i64);
        }
        let percent = (zoom * 100.0).round() as i64;
        format!("{percent}%")
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SnapshotTileRect {
    pub x: f64,
    pub y: f64,
    pub width: f64,
    pub height: f64,
}

pub struct ImageExportMath;

impl ImageExportMath {
    pub const DEFAULT_SCALE: f64 = 2.0;
    pub const DEFAULT_MAX_TILE_HEIGHT: f64 = 2000.0;
    pub const DEFAULT_MAX_TOTAL_HEIGHT: f64 = 24000.0;

    /// 限制导出缩放倍率在 [1.0, 3.0]，NaN 返回 DEFAULT_SCALE (2.0)
    pub fn clamped_scale(scale: f64) -> f64 {
        if scale.is_nan() {
            return Self::DEFAULT_SCALE;
        }
        scale.clamp(1.0, 3.0)
    }

    /// 将整页内容高度切分为连续不重叠的纵向分片矩形
    pub fn compute_vertical_tiles(
        content_width: f64,
        content_height: f64,
        viewport_height: f64,
        max_tile_height: f64,
        max_total_height: f64,
    ) -> Vec<SnapshotTileRect> {
        if !content_width.is_finite()
            || !content_height.is_finite()
            || !max_total_height.is_finite()
            || content_width <= 0.0
            || content_height <= 0.0
            || max_total_height <= 0.0
        {
            return Vec::new();
        }

        let effective_total_height = content_height.min(max_total_height);
        let step_height = viewport_height.min(max_tile_height).max(100.0);

        let mut tiles = Vec::new();
        let mut current_y = 0.0;

        while current_y < effective_total_height {
            let remaining = effective_total_height - current_y;
            let tile_height = step_height.min(remaining);
            if tile_height <= 0.0 {
                break;
            }
            tiles.push(SnapshotTileRect {
                x: 0.0,
                y: current_y,
                width: content_width,
                height: tile_height,
            });
            current_y += tile_height;
        }

        tiles
    }

    pub fn compute_vertical_tiles_default(
        content_width: f64,
        content_height: f64,
        viewport_height: f64,
    ) -> Vec<SnapshotTileRect> {
        Self::compute_vertical_tiles(
            content_width,
            content_height,
            viewport_height,
            Self::DEFAULT_MAX_TILE_HEIGHT,
            Self::DEFAULT_MAX_TOTAL_HEIGHT,
        )
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LogicalPoint {
    pub x: f64,
    pub y: f64,
}

#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LogicalRect {
    pub x: f64,
    pub y: f64,
    pub width: f64,
    pub height: f64,
}

pub struct WindowTabCycleMath;

impl WindowTabCycleMath {
    pub fn next_target_id<'a, T: PartialEq>(
        ordered_ids: &'a [T],
        current_id: Option<&T>,
        backward: bool,
    ) -> Option<&'a T> {
        if ordered_ids.len() < 2 {
            return None;
        }

        let current_index = current_id.and_then(|cid| ordered_ids.iter().position(|id| id == cid));
        match current_index {
            None => {
                if backward {
                    ordered_ids.last()
                } else {
                    ordered_ids.first()
                }
            }
            Some(idx) => {
                let next_idx = if backward {
                    (idx + ordered_ids.len() - 1) % ordered_ids.len()
                } else {
                    (idx + 1) % ordered_ids.len()
                };
                Some(&ordered_ids[next_idx])
            }
        }
    }

    /// 判断屏幕坐标点是否落在目标窗口的顶部横幅拖放合并热区内
    pub fn is_point_in_merge_drop_zone(
        point: LogicalPoint,
        target_window_frame: LogicalRect,
        top_banner_height: f64,
    ) -> bool {
        if !point.x.is_finite()
            || !point.y.is_finite()
            || !target_window_frame.x.is_finite()
            || !target_window_frame.y.is_finite()
            || !target_window_frame.width.is_finite()
            || !target_window_frame.height.is_finite()
            || !top_banner_height.is_finite()
            || target_window_frame.width <= 0.0
            || target_window_frame.height <= 0.0
            || top_banner_height <= 0.0
        {
            return false;
        }

        let min_x = target_window_frame.x;
        let max_x = target_window_frame.x + target_window_frame.width;
        let max_y = target_window_frame.y + target_window_frame.height;
        let min_y = max_y - top_banner_height;

        point.x >= min_x && point.x <= max_x && point.y >= min_y && point.y <= max_y
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WindowChromeLayout {
    pub top_chrome_inset: f64,
    pub toolbar_leading_inset: f64,
    pub shows_native_window_title: bool,
}

pub struct WindowChromeMetrics;

impl WindowChromeMetrics {
    pub const COMPACT_TOOLBAR_HEIGHT: f64 = 36.0;
    pub const COMPACT_PANE_HEADER_HEIGHT: f64 = 32.0;
    pub const COMPACT_STATUS_BAR_HEIGHT: f64 = 26.0;
    pub const STANDARD_TITLEBAR_SAFE_TOP: f64 = 28.0;
    pub const MULTI_TAB_FALLBACK_SAFE_TOP: f64 = 56.0;
    pub const TRAFFIC_LIGHT_LEADING_INSET: f64 = 78.0;
    pub const STANDARD_LEADING_INSET: f64 = 14.0;

    pub fn layout(
        is_tab_bar_visible: bool,
        is_full_screen: bool,
        reported_safe_area_top: f64,
    ) -> WindowChromeLayout {
        if is_full_screen {
            return WindowChromeLayout {
                top_chrome_inset: 0.0,
                toolbar_leading_inset: Self::STANDARD_LEADING_INSET,
                shows_native_window_title: false,
            };
        }
        if is_tab_bar_visible {
            let safe_top = if reported_safe_area_top.is_finite() && reported_safe_area_top > 32.0 {
                reported_safe_area_top
            } else {
                Self::MULTI_TAB_FALLBACK_SAFE_TOP
            };
            return WindowChromeLayout {
                top_chrome_inset: safe_top,
                toolbar_leading_inset: Self::STANDARD_LEADING_INSET,
                shows_native_window_title: true,
            };
        }
        WindowChromeLayout {
            top_chrome_inset: 0.0,
            toolbar_leading_inset: Self::TRAFFIC_LIGHT_LEADING_INSET,
            shows_native_window_title: false,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::{
        ImageExportMath, LogicalPoint, LogicalRect, SplitLayoutMath, WindowChromeLayout,
        WindowChromeMetrics, WindowTabCycleMath, WorkspaceLayoutMode, ZoomMath,
    };
    use crate::localization::{AppLanguage, FolioL10n};

    #[test]
    fn test_split_layout_math_clamping_and_default() {
        assert_eq!(SplitLayoutMath::DEFAULT_RATIO, 0.46);
        assert_eq!(SplitLayoutMath::clamp_ratio(0.1, 1000.0), 0.26);
        assert_eq!(SplitLayoutMath::clamp_ratio(0.9, 1000.0), 0.74);
        assert_eq!(SplitLayoutMath::clamp_ratio(0.1, 400.0), 0.25);
        assert_eq!(SplitLayoutMath::clamp_ratio(0.9, 400.0), 0.75);
        assert_eq!(SplitLayoutMath::clamp_ratio(0.5, 0.0), 0.46);
        assert_eq!(SplitLayoutMath::clamp_ratio(0.5, -10.0), 0.46);
    }

    #[test]
    fn test_split_layout_math_drag_calculation() {
        let ratio = SplitLayoutMath::ratio_from_drag(0.46, 100.0, 1000.0);
        assert!((ratio - 0.56).abs() < 0.0001);

        let negative_drag = SplitLayoutMath::ratio_from_drag(0.46, -400.0, 1000.0);
        assert_eq!(negative_drag, 0.26);
    }

    #[test]
    fn test_zoom_math_step_precision_and_bounds() {
        let mut zoom = 1.0;
        zoom = ZoomMath::step_up(zoom);
        assert_eq!(zoom, 1.1);
        zoom = ZoomMath::step_up(zoom);
        assert_eq!(zoom, 1.2);
        zoom = ZoomMath::step_up(zoom);
        assert_eq!(zoom, 1.3);
        assert_eq!(ZoomMath::percentage_string(zoom), "130%");
        assert_eq!(ZoomMath::percentage_string(1.0), "100%");

        assert_eq!(ZoomMath::step_up(2.0), 2.0);
        assert_eq!(ZoomMath::step_up(2.5), 2.0);
        assert_eq!(ZoomMath::step_down(0.5), 0.5);
        assert_eq!(ZoomMath::step_down(0.4), 0.5);
        assert_eq!(ZoomMath::step_down(1.0), 0.9);
    }

    #[test]
    fn test_workspace_layout_mode_metadata() {
        FolioL10n::with_language(AppLanguage::SimplifiedChinese, || {
            assert_eq!(
                WorkspaceLayoutMode::all_cases(),
                [
                    WorkspaceLayoutMode::Source,
                    WorkspaceLayoutMode::Split,
                    WorkspaceLayoutMode::Read
                ]
            );
            for mode in WorkspaceLayoutMode::all_cases() {
                assert!(!mode.id().is_empty());
                assert!(!mode.title().is_empty());
                assert!(!mode.symbol_name().is_empty());
                assert!(!mode.shortcut_hint().is_empty());
                assert!(!mode.shortcut_hint_windows().is_empty());
            }
            assert_eq!(WorkspaceLayoutMode::Source.title(), "源码");
            assert_eq!(WorkspaceLayoutMode::Split.title(), "分屏");
            assert_eq!(WorkspaceLayoutMode::Read.title(), "阅读");
            assert_eq!(
                WorkspaceLayoutMode::Source.symbol_name(),
                "chevron.left.forwardslash.chevron.right"
            );
            assert_eq!(
                WorkspaceLayoutMode::Split.symbol_name(),
                "rectangle.split.2x1"
            );
            assert_eq!(WorkspaceLayoutMode::Read.symbol_name(), "book");
            assert_eq!(WorkspaceLayoutMode::Source.shortcut_hint(), "⌘1");
            assert_eq!(WorkspaceLayoutMode::Split.shortcut_hint(), "⌘2");
            assert_eq!(WorkspaceLayoutMode::Read.shortcut_hint(), "⌘3");
            assert_eq!(
                WorkspaceLayoutMode::Source.shortcut_hint_windows(),
                "Ctrl+1"
            );
            assert_eq!(WorkspaceLayoutMode::Split.shortcut_hint_windows(), "Ctrl+2");
            assert_eq!(WorkspaceLayoutMode::Read.shortcut_hint_windows(), "Ctrl+3");
        });

        FolioL10n::with_language(AppLanguage::English, || {
            assert_eq!(WorkspaceLayoutMode::Source.title(), "Source");
            assert_eq!(WorkspaceLayoutMode::Split.title(), "Split");
            assert_eq!(WorkspaceLayoutMode::Read.title(), "Read");
        });
    }

    #[test]
    fn test_pane_width_plan_keeps_source_width_stable_across_read_and_split() {
        let total_width = 1220.0;
        let ratio = SplitLayoutMath::DEFAULT_RATIO;

        let split_plan = SplitLayoutMath::pane_width_plan(
            WorkspaceLayoutMode::Split,
            WorkspaceLayoutMode::Split,
            None,
            ratio,
            total_width,
            false,
        );
        let read_plan = SplitLayoutMath::pane_width_plan(
            WorkspaceLayoutMode::Read,
            WorkspaceLayoutMode::Read,
            None,
            ratio,
            total_width,
            false,
        );

        assert_eq!(split_plan.stable_source_width, read_plan.stable_source_width);
        assert_eq!(read_plan.left_width, 0.0);
        assert_eq!(read_plan.right_width, total_width);
    }

    #[test]
    fn test_pane_width_plan_defers_canvas_reflow_until_split_settles() {
        let total_width = 1220.0;
        let ratio = SplitLayoutMath::DEFAULT_RATIO;

        let clamped = SplitLayoutMath::clamp_ratio(ratio, total_width);
        let split_left = (total_width * clamped).max(280.0);
        let expected_split_right = (total_width - split_left - 1.0).max(280.0);

        let animating_plan = SplitLayoutMath::pane_width_plan(
            WorkspaceLayoutMode::Split,
            WorkspaceLayoutMode::Read,
            None,
            ratio,
            total_width,
            false,
        );
        assert_eq!(animating_plan.stable_canvas_width, total_width);

        let settled_plan = SplitLayoutMath::pane_width_plan(
            WorkspaceLayoutMode::Split,
            WorkspaceLayoutMode::Split,
            None,
            ratio,
            total_width,
            false,
        );
        assert_eq!(settled_plan.stable_canvas_width, expected_split_right);

        let dragging_plan = SplitLayoutMath::pane_width_plan(
            WorkspaceLayoutMode::Split,
            WorkspaceLayoutMode::Read,
            None,
            ratio,
            total_width,
            true,
        );
        assert_eq!(dragging_plan.stable_canvas_width, expected_split_right);
    }

    #[test]
    fn test_pane_width_plan_defers_source_reflow_and_preserves_hidden_canvas_across_source_split() {
        let total_width = 1220.0;
        let ratio = SplitLayoutMath::DEFAULT_RATIO;
        let clamped = SplitLayoutMath::clamp_ratio(ratio, total_width);
        let expected_split_left = (total_width * clamped).max(280.0);
        let expected_split_right = (total_width - expected_split_left - 1.0).max(280.0);

        let source_after_split = SplitLayoutMath::pane_width_plan(
            WorkspaceLayoutMode::Source,
            WorkspaceLayoutMode::Split,
            Some(WorkspaceLayoutMode::Source),
            ratio,
            total_width,
            false,
        );
        assert_eq!(source_after_split.stable_source_width, total_width);
        assert_eq!(source_after_split.stable_canvas_width, expected_split_right);

        let source_to_split_animating = SplitLayoutMath::pane_width_plan(
            WorkspaceLayoutMode::Split,
            WorkspaceLayoutMode::Split,
            Some(WorkspaceLayoutMode::Source),
            ratio,
            total_width,
            false,
        );
        assert_eq!(source_to_split_animating.stable_source_width, total_width);
        assert_eq!(
            source_to_split_animating.stable_canvas_width,
            expected_split_right
        );

        let source_to_split_settled = SplitLayoutMath::pane_width_plan(
            WorkspaceLayoutMode::Split,
            WorkspaceLayoutMode::Split,
            Some(WorkspaceLayoutMode::Split),
            ratio,
            total_width,
            false,
        );
        assert_eq!(
            source_to_split_settled.stable_source_width,
            expected_split_left
        );
        assert_eq!(
            source_to_split_settled.stable_canvas_width,
            expected_split_right
        );

        let dragging_from_source = SplitLayoutMath::pane_width_plan(
            WorkspaceLayoutMode::Split,
            WorkspaceLayoutMode::Read,
            Some(WorkspaceLayoutMode::Source),
            ratio,
            total_width,
            true,
        );
        assert_eq!(dragging_from_source.stable_source_width, expected_split_left);
        assert_eq!(
            dragging_from_source.stable_canvas_width,
            expected_split_right
        );

        let read_after_source = SplitLayoutMath::pane_width_plan(
            WorkspaceLayoutMode::Read,
            WorkspaceLayoutMode::Read,
            Some(WorkspaceLayoutMode::Source),
            ratio,
            total_width,
            false,
        );
        assert_eq!(read_after_source.stable_source_width, total_width);
        assert_eq!(read_after_source.stable_canvas_width, total_width);
    }

    #[test]
    fn test_image_export_math_clamped_scale_and_tiles_and_invalid_dimensions() {
        assert_eq!(ImageExportMath::clamped_scale(0.5), 1.0);
        assert_eq!(ImageExportMath::clamped_scale(-1.0), 1.0);
        assert_eq!(ImageExportMath::clamped_scale(0.0), 1.0);
        assert_eq!(ImageExportMath::clamped_scale(1.0), 1.0);
        assert_eq!(ImageExportMath::clamped_scale(2.0), 2.0);
        assert_eq!(ImageExportMath::clamped_scale(2.5), 2.5);
        assert_eq!(ImageExportMath::clamped_scale(3.0), 3.0);
        assert_eq!(ImageExportMath::clamped_scale(3.1), 3.0);
        assert_eq!(ImageExportMath::clamped_scale(10.0), 3.0);
        assert_eq!(ImageExportMath::clamped_scale(f64::NAN), 2.0);

        let short_tiles = ImageExportMath::compute_vertical_tiles_default(800.0, 600.0, 800.0);
        assert_eq!(short_tiles.len(), 1);
        assert_eq!(short_tiles[0].x, 0.0);
        assert_eq!(short_tiles[0].y, 0.0);
        assert_eq!(short_tiles[0].width, 800.0);
        assert_eq!(short_tiles[0].height, 600.0);

        let long_tiles = ImageExportMath::compute_vertical_tiles_default(1024.0, 5200.0, 800.0);
        assert_eq!(long_tiles.len(), 7);
        let mut expected_y = 0.0;
        for tile in &long_tiles {
            assert_eq!(tile.x, 0.0);
            assert_eq!(tile.width, 1024.0);
            assert_eq!(tile.y, expected_y);
            assert!(tile.height > 0.0);
            expected_y += tile.height;
        }
        assert_eq!(expected_y, 5200.0);
        let last = long_tiles.last().unwrap();
        assert_eq!(last.y + last.height, 5200.0);
        assert_eq!(last.height, 400.0);

        let max_total = ImageExportMath::DEFAULT_MAX_TOTAL_HEIGHT;
        let capped_tiles = ImageExportMath::compute_vertical_tiles(
            800.0,
            100000.0,
            800.0,
            ImageExportMath::DEFAULT_MAX_TILE_HEIGHT,
            max_total,
        );
        assert!(!capped_tiles.is_empty());
        let total_covered: f64 = capped_tiles.iter().map(|t| t.height).sum();
        assert_eq!(total_covered, max_total);
        assert_eq!(
            capped_tiles.last().unwrap().y + capped_tiles.last().unwrap().height,
            max_total
        );

        assert!(
            ImageExportMath::compute_vertical_tiles_default(0.0, 1000.0, 800.0).is_empty()
        );
        assert!(
            ImageExportMath::compute_vertical_tiles_default(-100.0, 1000.0, 800.0).is_empty()
        );
        assert!(
            ImageExportMath::compute_vertical_tiles_default(800.0, 0.0, 800.0).is_empty()
        );
        assert!(
            ImageExportMath::compute_vertical_tiles_default(800.0, -500.0, 800.0).is_empty()
        );
        assert!(ImageExportMath::compute_vertical_tiles_default(0.0, 0.0, 800.0).is_empty());
        assert!(
            ImageExportMath::compute_vertical_tiles_default(-10.0, -10.0, 800.0).is_empty()
        );
    }

    #[test]
    fn test_window_tab_cycle_math_next_target_and_drop_zone() {
        let window_ids = vec!["win-A", "win-B", "win-C"];
        assert_eq!(
            WindowTabCycleMath::next_target_id(&window_ids, Some(&"win-A"), false),
            Some(&"win-B")
        );
        assert_eq!(
            WindowTabCycleMath::next_target_id(&window_ids, Some(&"win-B"), false),
            Some(&"win-C")
        );
        assert_eq!(
            WindowTabCycleMath::next_target_id(&window_ids, Some(&"win-C"), false),
            Some(&"win-A")
        );

        assert_eq!(
            WindowTabCycleMath::next_target_id(&window_ids, Some(&"win-A"), true),
            Some(&"win-C")
        );
        assert_eq!(
            WindowTabCycleMath::next_target_id(&window_ids, Some(&"win-C"), true),
            Some(&"win-B")
        );
        assert_eq!(
            WindowTabCycleMath::next_target_id(&window_ids, Some(&"win-B"), true),
            Some(&"win-A")
        );

        let empty: Vec<&str> = Vec::new();
        assert_eq!(
            WindowTabCycleMath::next_target_id(&empty, None, false),
            None
        );
        assert_eq!(
            WindowTabCycleMath::next_target_id(&empty, Some(&"win-1"), true),
            None
        );

        let single = vec!["win-1"];
        assert_eq!(
            WindowTabCycleMath::next_target_id(&single, Some(&"win-1"), false),
            None
        );
        assert_eq!(
            WindowTabCycleMath::next_target_id(&single, Some(&"win-1"), true),
            None
        );
        assert_eq!(
            WindowTabCycleMath::next_target_id(&single, None, false),
            None
        );

        assert_eq!(
            WindowTabCycleMath::next_target_id(&window_ids, None, false),
            Some(&"win-A")
        );
        assert_eq!(
            WindowTabCycleMath::next_target_id(&window_ids, None, true),
            Some(&"win-C")
        );
        assert_eq!(
            WindowTabCycleMath::next_target_id(&window_ids, Some(&"unknown"), false),
            Some(&"win-A")
        );
        assert_eq!(
            WindowTabCycleMath::next_target_id(&window_ids, Some(&"unknown"), true),
            Some(&"win-C")
        );

        let frame = LogicalRect {
            x: 100.0,
            y: 200.0,
            width: 800.0,
            height: 600.0,
        };
        assert!(WindowTabCycleMath::is_point_in_merge_drop_zone(
            LogicalPoint { x: 500.0, y: 760.0 },
            frame,
            68.0
        ));
        assert!(WindowTabCycleMath::is_point_in_merge_drop_zone(
            LogicalPoint { x: 100.0, y: 732.0 },
            frame,
            68.0
        ));
        assert!(WindowTabCycleMath::is_point_in_merge_drop_zone(
            LogicalPoint { x: 900.0, y: 800.0 },
            frame,
            68.0
        ));
        assert!(!WindowTabCycleMath::is_point_in_merge_drop_zone(
            LogicalPoint { x: 500.0, y: 700.0 },
            frame,
            68.0
        ));
        assert!(!WindowTabCycleMath::is_point_in_merge_drop_zone(
            LogicalPoint { x: 500.0, y: 200.0 },
            frame,
            68.0
        ));
        assert!(!WindowTabCycleMath::is_point_in_merge_drop_zone(
            LogicalPoint { x: 500.0, y: 801.0 },
            frame,
            68.0
        ));
        assert!(!WindowTabCycleMath::is_point_in_merge_drop_zone(
            LogicalPoint { x: 99.0, y: 760.0 },
            frame,
            68.0
        ));
        assert!(!WindowTabCycleMath::is_point_in_merge_drop_zone(
            LogicalPoint { x: 901.0, y: 760.0 },
            frame,
            68.0
        ));
        assert!(!WindowTabCycleMath::is_point_in_merge_drop_zone(
            LogicalPoint { x: 500.0, y: 760.0 },
            LogicalRect {
                x: 0.0,
                y: 0.0,
                width: 0.0,
                height: 600.0,
            },
            68.0
        ));
        assert!(!WindowTabCycleMath::is_point_in_merge_drop_zone(
            LogicalPoint { x: 500.0, y: 760.0 },
            frame,
            0.0
        ));
        assert!(!WindowTabCycleMath::is_point_in_merge_drop_zone(
            LogicalPoint {
                x: f64::NAN,
                y: 760.0,
            },
            frame,
            68.0
        ));
    }

    #[test]
    fn test_window_chrome_metrics_single_multi_tab_and_full_screen() {
        assert_eq!(WindowChromeMetrics::COMPACT_TOOLBAR_HEIGHT, 36.0);
        assert_eq!(WindowChromeMetrics::COMPACT_PANE_HEADER_HEIGHT, 32.0);
        assert_eq!(WindowChromeMetrics::COMPACT_STATUS_BAR_HEIGHT, 26.0);

        // Single window
        assert_eq!(
            WindowChromeMetrics::layout(false, false, 28.0),
            WindowChromeLayout {
                top_chrome_inset: 0.0,
                toolbar_leading_inset: 78.0,
                shows_native_window_title: false,
            }
        );

        // Multi-tab
        assert_eq!(
            WindowChromeMetrics::layout(true, false, 56.0),
            WindowChromeLayout {
                top_chrome_inset: 56.0,
                toolbar_leading_inset: 14.0,
                shows_native_window_title: true,
            }
        );

        // Multi-tab fallback when reported_safe_area_top <= 32.0 or non-finite
        let expected_fallback = WindowChromeLayout {
            top_chrome_inset: 56.0,
            toolbar_leading_inset: 14.0,
            shows_native_window_title: true,
        };
        assert_eq!(
            WindowChromeMetrics::layout(true, false, 0.0),
            expected_fallback
        );
        assert_eq!(
            WindowChromeMetrics::layout(true, false, 32.0),
            expected_fallback
        );
        assert_eq!(
            WindowChromeMetrics::layout(true, false, f64::NAN),
            expected_fallback
        );

        // Full screen
        assert_eq!(
            WindowChromeMetrics::layout(true, true, 56.0),
            WindowChromeLayout {
                top_chrome_inset: 0.0,
                toolbar_leading_inset: 14.0,
                shows_native_window_title: false,
            }
        );
    }
}
