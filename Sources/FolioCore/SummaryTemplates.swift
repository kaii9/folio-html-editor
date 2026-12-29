import Foundation

public struct SummaryTemplate: Identifiable, Sendable {
    public let id: String
    public let name: String
    public let description: String
    public let html: String

    public init(id: String, name: String, description: String, html: String) {
        self.id = id
        self.name = name
        self.description = description
        self.html = html
    }
}

public enum SummaryTemplates {

    private static let baseCSS = """
        :root {
          --bg: #ffffff;
          --card-bg: #fbfbfd;
          --text-primary: #1d1d1f;
          --text-secondary: #86868b;
          --border: #e5e5e7;
          --accent: #0071e3;
          --accent-light: #e8f2fe;
          --code-bg: #f5f5f7;
          --callout-info-bg: #f0f7ff;
          --callout-info-border: #cce4ff;
          --callout-warn-bg: #fff9eb;
          --callout-warn-border: #ffe8b3;
          --callout-tip-bg: #f2fbf5;
          --callout-tip-border: #c7f1d4;
        }
        @media (prefers-color-scheme: dark) {
          :root {
            --bg: #1c1c1e;
            --card-bg: #2c2c2e;
            --text-primary: #f5f5f7;
            --text-secondary: #a1a1a6;
            --border: #38383a;
            --accent: #2997ff;
            --accent-light: #162c46;
            --code-bg: #242426;
            --callout-info-bg: #15263a;
            --callout-info-border: #1e3d5f;
            --callout-warn-bg: #332711;
            --callout-warn-border: #5c451a;
            --callout-tip-bg: #153120;
            --callout-tip-border: #1f5130;
          }
        }
        * { box-sizing: border-box; }
        body {
          font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Helvetica, Arial, sans-serif;
          background-color: var(--bg);
          color: var(--text-primary);
          line-height: 1.68;
          margin: 0;
          padding: 2.5rem 1.5rem;
          display: flex;
          justify-content: center;
        }
        .container {
          width: 100%;
          max-width: 820px;
        }
        h1, h2, h3, h4 {
          font-weight: 600;
          line-height: 1.3;
          margin-top: 1.8em;
          margin-bottom: 0.6em;
          letter-spacing: -0.015em;
        }
        h1 { font-size: 2.1rem; margin-top: 0.5em; }
        h2 { font-size: 1.5rem; border-bottom: 1px solid var(--border); padding-bottom: 0.3em; }
        h3 { font-size: 1.2rem; }
        p { margin: 0.8em 0; }
        a { color: var(--accent); text-decoration: none; }
        a:hover { text-decoration: underline; }
        code {
          font-family: "SF Mono", Menlo, Consolas, Monaco, monospace;
          font-size: 0.88em;
          background: var(--code-bg);
          padding: 0.2em 0.4em;
          border-radius: 4px;
        }
        pre {
          background: var(--code-bg);
          border: 1px solid var(--border);
          border-radius: 8px;
          padding: 1rem 1.2rem;
          overflow-x: auto;
          line-height: 1.5;
        }
        pre code {
          background: transparent;
          padding: 0;
          font-size: 0.9em;
        }
        blockquote {
          border-left: 3px solid var(--accent);
          margin: 1.2em 0;
          padding: 0.4em 1.2em;
          color: var(--text-secondary);
          background: var(--card-bg);
          border-radius: 0 6px 6px 0;
        }
        table {
          width: 100%;
          border-collapse: collapse;
          margin: 1.4em 0;
          border-radius: 8px;
          overflow: hidden;
          border: 1px solid var(--border);
        }
        th, td {
          padding: 0.75rem 1rem;
          text-align: left;
          border-bottom: 1px solid var(--border);
        }
        th {
          background: var(--card-bg);
          font-weight: 600;
        }
        tr:last-child td { border-bottom: none; }
        .callout {
          border-left: 4px solid var(--accent);
          background: var(--callout-info-bg);
          border-color: var(--accent);
          padding: 0.9rem 1.2rem;
          border-radius: 6px;
          margin: 1.2rem 0;
        }
        .callout-warn {
          background: var(--callout-warn-bg);
          border-color: #f5a623;
        }
        .callout-tip {
          background: var(--callout-tip-bg);
          border-color: #34c759;
        }
        details {
          background: var(--card-bg);
          border: 1px solid var(--border);
          border-radius: 8px;
          padding: 0.8rem 1.2rem;
          margin: 1rem 0;
        }
        summary {
          font-weight: 600;
          cursor: pointer;
          user-select: none;
        }
        ul.task-list {
          list-style: none;
          padding-left: 0;
        }
        ul.task-list li {
          display: flex;
          align-items: baseline;
          gap: 0.5rem;
          margin: 0.4rem 0;
        }
        hr {
          border: none;
          border-top: 1px solid var(--border);
          margin: 2.2rem 0;
        }
    """

    public static let blank = SummaryTemplate(
        id: "blank",
        name: "现代空白总结",
        description: "轻量自适应排版，适合自由书写与快速记录",
        html: """
        <!DOCTYPE html>
        <html lang="zh-CN">
        <head>
          <meta charset="utf-8">
          <meta name="viewport" content="width=device-width, initial-scale=1.0">
          <title>未命名总结</title>
          <style>
        \(baseCSS)
            .container {
              max-width: 680px;
            }
            body {
              line-height: 1.9;
            }
            h1, h2, h3, h4 {
              font-family: "Songti SC", "STSong", "Noto Serif SC", Georgia, serif;
              letter-spacing: -0.01em;
            }
            p {
              margin: 1.25em 0;
            }
            blockquote {
              border-left: 2px solid var(--accent);
              background: transparent;
              padding: 0.6em 1.5em;
              margin: 1.8em 0;
              font-family: "Songti SC", "STSong", "Noto Serif SC", Georgia, serif;
              font-size: 1.05em;
              color: var(--text-secondary);
            }
          </style>
        </head>
        <body>
          <div class="container">
            <h1 id="folio-h-0">未命名总结</h1>
            <p>在此开启您的深度思考与总结。输入 <code>/</code> 可唤出排版命令菜单，快速插入标题、引文、代码块与结构化图表。</p>
            <blockquote>“在繁复的信息流中，唯有沉淀下来的结构化思考，能穿越时间。”</blockquote>
            <p>无论是阅读札记、工程复盘，还是灵感速记，优雅的排版都能让文字更有力量。</p>
          </div>
        </body>
        </html>
        """
    )

    public static let techSummary = SummaryTemplate(
        id: "tech-summary",
        name: "技术与读书深度总结",
        description: "包含核心结论、架构对比、实现细节与待办清单的高质量总结模板",
        html: """
        <!DOCTYPE html>
        <html lang="zh-CN">
        <head>
          <meta charset="utf-8">
          <meta name="viewport" content="width=device-width, initial-scale=1.0">
          <title>技术与读书深度总结</title>
          <style>
        \(baseCSS)
            .meta-bar {
              display: flex;
              gap: 1.5rem;
              font-size: 0.9rem;
              color: var(--text-secondary);
              margin-bottom: 2rem;
              border-bottom: 1px solid var(--border);
              padding-bottom: 0.8rem;
            }
          </style>
        </head>
        <body>
          <div class="container">
            <h1 id="folio-h-0">技术与读书深度总结</h1>
            <div class="meta-bar">
              <span>👤 记录人：作者</span>
              <span>📅 日期：2026-12-28</span>
              <span>🏷️ 标签：架构 · 总结 · 最佳实践</span>
            </div>

            <div class="callout">
              <strong>📌 核心摘要</strong>：本篇梳理了系统设计的关键考量、实际落地中的工程权衡，以及下一阶段的攻坚重点。
            </div>

            <h2 id="folio-h-1">1. 背景与核心目标</h2>
            <p>在面对复杂场景时，传统的集中式方案面临扩展性瓶颈。引入模块化无损管道后，系统吞吐与稳定度均得到显著提升。</p>

            <h2 id="folio-h-2">2. 方案对比与评估</h2>
            <table>
              <thead>
                <tr>
                  <th>评估维度</th>
                  <th>传统方案</th>
                  <th>优化后方案</th>
                  <th>提升幅度</th>
                </tr>
              </thead>
              <tbody>
                <tr>
                  <td>数据完整性</td>
                  <td>可能污染原始 DOM</td>
                  <td>100% 壳体无损隔离</td>
                  <td>质的飞跃</td>
                </tr>
                <tr>
                  <td>响应延迟</td>
                  <td>~120ms</td>
                  <td>&lt; 16ms</td>
                  <td>86% ↓</td>
                </tr>
              </tbody>
            </table>

            <h2 id="folio-h-3">3. 核心实现与关键代码</h2>
            <pre><code class="language-swift">// 核心拆解逻辑示例
            let model = HTMLRoundTripper.decompose(inputHTML)
            let editable = HTMLRoundTripper.buildEditableHTML(from: model)
            </code></pre>

            <div class="callout callout-warn">
              <strong>⚠️ 避坑提醒</strong>：在处理富文本编辑时，务必注意输入法合成态（IME composition），避免中文拼音组字被打断。
            </div>

            <details>
              <summary>展开查看更多备忘细节</summary>
              <p>针对深层嵌套标签，需要采用稳健的分段扫描机制，严格确保闭合对齐。</p>
            </details>

            <h2 id="folio-h-4">4. 下一步行动清单</h2>
            <ul class="task-list">
              <li><input type="checkbox" checked> 完成核心数据流设计与单元测试</li>
              <li><input type="checkbox"> 完善 macOS 快捷键绑定与主菜单</li>
              <li><input type="checkbox"> 开展全面端到端回归验收</li>
            </ul>
          </div>
        </body>
        </html>
        """
    )

    public static let meetingMinutes = SummaryTemplate(
        id: "meeting-minutes",
        name: "高效会议纪要",
        description: "包含参会人、讨论议题、核心决议与待办责任人的规范纪要",
        html: """
        <!DOCTYPE html>
        <html lang="zh-CN">
        <head>
          <meta charset="utf-8">
          <meta name="viewport" content="width=device-width, initial-scale=1.0">
          <title>项目季度复盘与行动计划会议</title>
          <style>
        \(baseCSS)
            .info-card {
              background: var(--card-bg);
              border: 1px solid var(--border);
              border-radius: 8px;
              padding: 1rem 1.4rem;
              margin: 1.2rem 0;
              display: grid;
              grid-template-columns: repeat(2, 1fr);
              gap: 0.8rem;
              font-size: 0.92rem;
            }
          </style>
        </head>
        <body>
          <div class="container">
            <h1 id="folio-h-0">项目季度复盘与行动计划会议</h1>

            <div class="info-card">
              <div><strong>📅 会议时间：</strong>2026-12-28 14:00 - 15:30</div>
              <div><strong>📍 会议地点：</strong>线上会议室 A</div>
              <div><strong>👥 参会人员：</strong>产品、研发、设计全员</div>
              <div><strong>📝 纪要整理：</strong>负责人</div>
            </div>

            <div class="callout callout-tip">
              <strong>📢 核心决议</strong>：全体一致同意以原生体验为基准，在下一季度全面推进无损 HTML 文档编辑方案落地。
            </div>

            <h2 id="folio-h-1">一、议题讨论摘要</h2>
            <p>本次会议围绕近期用户对单文件富交互总结文档的可读可改诉求展开，梳理出三大核心改进方向：</p>
            <ul>
              <li><strong>视觉高保真</strong>：完全保留已有样式、排版和自定义组件。</li>
              <li><strong>操作零门槛</strong>：划词工具栏与 <code>/</code> 斜杠命令无缝呼应。</li>
              <li><strong>系统级集成</strong>：多窗口、撤销重做与磁盘同步全量对齐 macOS 原生规范。</li>
            </ul>

            <h2 id="folio-h-2">二、待办事项分工</h2>
            <table>
              <thead>
                <tr>
                  <th>事项说明</th>
                  <th>责任人</th>
                  <th>截止时间</th>
                  <th>当前状态</th>
                </tr>
              </thead>
              <tbody>
                <tr>
                  <td>核心往返管道测试覆盖</td>
                  <td>研发团队</td>
                  <td>本周五</td>
                  <td>进行中</td>
                </tr>
                <tr>
                  <td>设计规范与视觉微调</td>
                  <td>体验设计</td>
                  <td>下周二</td>
                  <td>排期中</td>
                </tr>
              </tbody>
            </table>
          </div>
        </body>
        </html>
        """
    )

    public static let all: [SummaryTemplate] = [
        blank,
        techSummary,
        meetingMinutes
    ]
}
