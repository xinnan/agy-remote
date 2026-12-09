import Foundation

/// Injects an authentic iOS 27 Liquid Glass aesthetic into the AGY Remote WebView
/// dashboard without requiring any server-side changes. Toggleable from Server Settings.
enum LiquidGlassWebTheme {
    static let css: String = #"""
    html.agy-liquid-glass {
      --lg-surface: rgba(255, 255, 255, 0.58);
      --lg-surface-strong: rgba(255, 255, 255, 0.74);
      --lg-surface-subtle: rgba(255, 255, 255, 0.42);
      --lg-border: rgba(255, 255, 255, 0.68);
      --lg-hairline: rgba(15, 23, 42, 0.08);
      --lg-highlight: rgba(255, 255, 255, 0.86);
      --lg-shadow: 0 10px 30px rgba(15, 23, 42, 0.08), inset 0 1px 0 rgba(255, 255, 255, 0.82);
      --lg-pill-shadow: 0 4px 14px rgba(15, 23, 42, 0.07), inset 0 1px 0 rgba(255, 255, 255, 0.88);
      --lg-backdrop: radial-gradient(circle at 86% -6%, rgba(45, 212, 191, 0.24), transparent 44%),
                     radial-gradient(circle at 10% 88%, rgba(56, 189, 248, 0.20), transparent 46%),
                     linear-gradient(155deg, #eef6f5 0%, #f4f7fb 52%, #edf3f8 100%);
    }

    @media (prefers-color-scheme: dark) {
      html.agy-liquid-glass:not([data-theme="light"]) {
        --lg-surface: rgba(22, 29, 39, 0.56);
        --lg-surface-strong: rgba(22, 29, 39, 0.72);
        --lg-surface-subtle: rgba(34, 44, 58, 0.46);
        --lg-border: rgba(255, 255, 255, 0.14);
        --lg-hairline: rgba(255, 255, 255, 0.09);
        --lg-highlight: rgba(255, 255, 255, 0.20);
        --lg-shadow: 0 12px 34px rgba(0, 0, 0, 0.42), inset 0 1px 0 rgba(255, 255, 255, 0.16);
        --lg-pill-shadow: 0 4px 16px rgba(0, 0, 0, 0.30), inset 0 1px 0 rgba(255, 255, 255, 0.18);
        --lg-backdrop: radial-gradient(circle at 85% -8%, rgba(20, 184, 166, 0.24), transparent 44%),
                       radial-gradient(circle at 12% 86%, rgba(14, 165, 233, 0.18), transparent 46%),
                       linear-gradient(160deg, #070d14 0%, #0d131c 54%, #090d14 100%);
      }
    }

    html.agy-liquid-glass[data-theme="dark"] {
      --lg-surface: rgba(22, 29, 39, 0.56);
      --lg-surface-strong: rgba(22, 29, 39, 0.72);
      --lg-surface-subtle: rgba(34, 44, 58, 0.46);
      --lg-border: rgba(255, 255, 255, 0.14);
      --lg-hairline: rgba(255, 255, 255, 0.09);
      --lg-highlight: rgba(255, 255, 255, 0.20);
      --lg-shadow: 0 12px 34px rgba(0, 0, 0, 0.42), inset 0 1px 0 rgba(255, 255, 255, 0.16);
      --lg-pill-shadow: 0 4px 16px rgba(0, 0, 0, 0.30), inset 0 1px 0 rgba(255, 255, 255, 0.18);
      --lg-backdrop: radial-gradient(circle at 85% -8%, rgba(20, 184, 166, 0.24), transparent 44%),
                     radial-gradient(circle at 12% 86%, rgba(14, 165, 233, 0.18), transparent 46%),
                     linear-gradient(160deg, #070d14 0%, #0d131c 54%, #090d14 100%);
    }

    html.agy-liquid-glass,
    html.agy-liquid-glass body {
      background: var(--lg-backdrop) !important;
      background-attachment: fixed !important;
    }

    html.agy-liquid-glass .app-shell {
      background: transparent !important;
    }

    html.agy-liquid-glass .topbar {
      background: var(--lg-surface) !important;
      -webkit-backdrop-filter: blur(28px) saturate(195%) !important;
      backdrop-filter: blur(28px) saturate(195%) !important;
      border-bottom: 1px solid var(--lg-border) !important;
      box-shadow: 0 4px 20px rgba(0, 0, 0, 0.05), inset 0 -0.5px 0 var(--lg-hairline) !important;
    }

    html.agy-liquid-glass .filter-bar,
    html.agy-liquid-glass .subagent-strip,
    html.agy-liquid-glass .handoff-banner {
      background: var(--lg-surface-subtle) !important;
      -webkit-backdrop-filter: blur(22px) saturate(180%) !important;
      backdrop-filter: blur(22px) saturate(180%) !important;
      border-bottom: 1px solid var(--lg-hairline) !important;
    }

    html.agy-liquid-glass .composer,
    html.agy-liquid-glass .subagent-readonly-bar {
      background: var(--lg-surface-strong) !important;
      -webkit-backdrop-filter: blur(32px) saturate(200%) !important;
      backdrop-filter: blur(32px) saturate(200%) !important;
      border-top: 1px solid var(--lg-border) !important;
      box-shadow: 0 -8px 26px rgba(0, 0, 0, 0.06), inset 0 1px 0 var(--lg-highlight) !important;
    }

    html.agy-liquid-glass .conv-card,
    html.agy-liquid-glass .msg-card-assistant,
    html.agy-liquid-glass .quota-group-card,
    html.agy-liquid-glass .ctx-summary-card,
    html.agy-liquid-glass .sa-card,
    html.agy-liquid-glass .ask-card,
    html.agy-liquid-glass .handoff-info-card,
    html.agy-liquid-glass .tool-details {
      background: var(--lg-surface) !important;
      -webkit-backdrop-filter: blur(22px) saturate(180%) !important;
      backdrop-filter: blur(22px) saturate(180%) !important;
      border: 1px solid var(--lg-border) !important;
      box-shadow: var(--lg-shadow) !important;
      border-radius: 18px !important;
      transition: transform 0.18s cubic-bezier(0.22, 1, 0.36, 1), background-color 0.2s ease !important;
    }

    html.agy-liquid-glass .conv-card:active {
      transform: scale(0.985) !important;
    }

    html.agy-liquid-glass .msg-bubble-user {
      background: linear-gradient(145deg, rgba(20, 184, 166, 0.88), rgba(15, 118, 110, 0.94)) !important;
      border: 1px solid rgba(255, 255, 255, 0.28) !important;
      box-shadow: 0 8px 22px rgba(15, 118, 110, 0.28), inset 0 1px 0 rgba(255, 255, 255, 0.42) !important;
      border-radius: 20px 20px 6px 20px !important;
    }

    html.agy-liquid-glass .seg-control,
    html.agy-liquid-glass .search-wrap,
    html.agy-liquid-glass .project-picker-btn,
    html.agy-liquid-glass .icon-btn,
    html.agy-liquid-glass .btn-ghost,
    html.agy-liquid-glass .btn-outline,
    html.agy-liquid-glass .ctx-pill,
    html.agy-liquid-glass .composer-tool-btn,
    html.agy-liquid-glass .attach-action-btn,
    html.agy-liquid-glass .pill,
    html.agy-liquid-glass .fab-bottom {
      background: var(--lg-surface) !important;
      -webkit-backdrop-filter: blur(22px) saturate(190%) !important;
      backdrop-filter: blur(22px) saturate(190%) !important;
      border: 1px solid var(--lg-border) !important;
      box-shadow: var(--lg-pill-shadow) !important;
      border-radius: 999px !important;
      transition: transform 0.16s cubic-bezier(0.22, 1, 0.36, 1) !important;
    }

    html.agy-liquid-glass .icon-btn:active,
    html.agy-liquid-glass .btn-primary:active,
    html.agy-liquid-glass .btn-ghost:active,
    html.agy-liquid-glass .project-picker-btn:active,
    html.agy-liquid-glass .fab-bottom:active {
      transform: scale(0.94) !important;
    }

    html.agy-liquid-glass .seg-btn {
      border-radius: 999px !important;
    }

    html.agy-liquid-glass .seg-btn.active {
      background: var(--lg-surface-strong) !important;
      box-shadow: 0 2px 10px rgba(0, 0, 0, 0.08), inset 0 1px 0 var(--lg-highlight) !important;
    }

    html.agy-liquid-glass .btn-primary,
    html.agy-liquid-glass .send-btn {
      background: linear-gradient(145deg, rgba(20, 184, 166, 0.92), rgba(15, 118, 110, 0.96)) !important;
      border: 1px solid rgba(255, 255, 255, 0.34) !important;
      box-shadow: 0 6px 18px rgba(15, 118, 110, 0.30), inset 0 1px 0 rgba(255, 255, 255, 0.45) !important;
      border-radius: 999px !important;
    }

    html.agy-liquid-glass .composer-row textarea,
    html.agy-liquid-glass .field-input,
    html.agy-liquid-glass .field-textarea {
      background: var(--lg-surface-subtle) !important;
      -webkit-backdrop-filter: blur(18px) saturate(170%) !important;
      backdrop-filter: blur(18px) saturate(170%) !important;
      border: 1px solid var(--lg-border) !important;
      border-radius: 18px !important;
      box-shadow: inset 0 1px 2px rgba(0, 0, 0, 0.04) !important;
    }

    html.agy-liquid-glass .modal-backdrop {
      background: rgba(6, 12, 20, 0.34) !important;
      -webkit-backdrop-filter: blur(10px) !important;
      backdrop-filter: blur(10px) !important;
    }

    html.agy-liquid-glass .sheet {
      background: var(--lg-surface-strong) !important;
      -webkit-backdrop-filter: blur(38px) saturate(210%) !important;
      backdrop-filter: blur(38px) saturate(210%) !important;
      border-top: 1px solid var(--lg-border) !important;
      border-radius: 28px 28px 0 0 !important;
      box-shadow: 0 -14px 44px rgba(0, 0, 0, 0.24), inset 0 1px 0 var(--lg-highlight) !important;
    }

    html.agy-liquid-glass .sheet-header,
    html.agy-liquid-glass .sheet-footer {
      background: transparent !important;
      border-color: var(--lg-hairline) !important;
    }

    html.agy-liquid-glass .action-item,
    html.agy-liquid-glass .project-opt {
      background: var(--lg-surface-subtle) !important;
      border: 1px solid var(--lg-border) !important;
      border-radius: 16px !important;
      box-shadow: inset 0 1px 0 var(--lg-highlight) !important;
    }

    html.agy-liquid-glass .toast {
      background: var(--lg-surface-strong) !important;
      color: var(--text) !important;
      -webkit-backdrop-filter: blur(28px) saturate(200%) !important;
      backdrop-filter: blur(28px) saturate(200%) !important;
      border: 1px solid var(--lg-border) !important;
      border-radius: 999px !important;
      box-shadow: var(--lg-shadow) !important;
    }

    @media (prefers-reduced-transparency: reduce) {
      html.agy-liquid-glass .topbar,
      html.agy-liquid-glass .composer,
      html.agy-liquid-glass .sheet,
      html.agy-liquid-glass .conv-card,
      html.agy-liquid-glass .msg-card-assistant {
        -webkit-backdrop-filter: none !important;
        backdrop-filter: none !important;
        background: var(--surface) !important;
      }
    }
    """#

    static func makeInjectorScript(enabled: Bool) -> String {
        let cssLiteral: String
        if let encoded = try? JSONSerialization.data(withJSONObject: [css]),
           let arr = String(data: encoded, encoding: .utf8),
           arr.count >= 2 {
            cssLiteral = String(arr.dropFirst().dropLast())
        } else {
            cssLiteral = "\"\""
        }
        let flag = enabled ? "true" : "false"
        return """
        (function() {
          var STYLE_ID = 'agy-ios-liquid-glass-style';
          var CSS_TEXT = \(cssLiteral);
          function applyLiquidGlass(enabled) {
            try {
              var root = document.documentElement;
              if (!root) return;
              if (enabled) {
                root.classList.add('agy-liquid-glass');
                if (!document.getElementById(STYLE_ID)) {
                  var style = document.createElement('style');
                  style.id = STYLE_ID;
                  style.textContent = CSS_TEXT;
                  (document.head || root).appendChild(style);
                }
              } else {
                root.classList.remove('agy-liquid-glass');
              }
            } catch (e) {}
          }
          window.__agySetLiquidGlass = applyLiquidGlass;
          if (document.readyState === 'loading') {
            document.addEventListener('DOMContentLoaded', function() { applyLiquidGlass(\(flag)); }, { once: true });
          }
          applyLiquidGlass(\(flag));
        })();
        """
    }
}
