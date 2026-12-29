let
  models = import ../shared/models.nix;
in
{
  # The built-in provider retains its auth and Responses transport. Explicit
  # catalog entries also work before the bundled models.dev list catches up.
  openai.models = models.openai;

  "hhdev-openai" = {
    canonical = "openai";
    package = "@opencode/ai/providers/openai/responses";
    name = "HHDev Gateway";
    settings = {
      baseURL = "https://llmgtw.hhdev.ru/proxy/openai/";
      apiKey = "{env:HHDEV_API_KEY}";
      transport = "http";
    };
    # Gateway Responses tool calls were last verified for gpt-6.3-astra on
    # 2026-12-29; legacy GPT-5.x extras stay dropped.
    models = models.openai;
  };

  "hhdev-anthropic" = {
    name = "HHDev Anthropic Gateway";
    canonical = "anthropic";
    package = "@opencode/ai/providers/anthropic";
    # hhdev rejects thinking.adaptive.block_binding even for current Claude
    # models. This override is model-only and leaves direct Anthropic intact.
    models = builtins.mapAttrs (
      _: model:
      model
      // {
        compatibility.supportsThinkingBlockBinding = false;
      }
    ) models.anthropic;
    settings = {
      apiKey = "{env:HHDEV_API_KEY}";
      baseURL = "https://llmgtw.hhdev.ru/proxy/anthropic/v1";
    };
    headers = {
      "anthropic-version" = "2023-06-01";
    };
  };

  # The gateway's deepseek-flash alias now advertises V4.1 Flash. Keep the
  # old request budgets until larger outputs and tool round trips are verified;
  # the self-hosted hhdev-deepseek-v4-flash remains the routed backup.
  "hhdev-deepseek" = {
    name = "HHDev DeepSeek Gateway";
    canonical = "deepseek";
    package = "@opencode/ai/providers/openai-compatible";
    models = {
      "deepseek-flash" = {
        name = "DeepSeek V4.1 Flash";
        body = {
          max_tokens = 2048;
          temperature = 0.3;
        };
      };
      "deepseek-v4-pro" = {
        name = "DeepSeek V4 Pro";
        body = {
          max_tokens = 4096;
          temperature = 0.3;
        };
      };
    };
    settings = {
      apiKey = "{env:HHDEV_API_KEY}";
      baseURL = "https://llmgtw.hhdev.ru/proxy/deepseek";
    };
  };

  "hhdev-google" = {
    name = "HHDev Google Gateway";
    canonical = "google";
    package = "@opencode/ai/providers/google";
    settings = {
      apiKey = "{env:HHDEV_API_KEY}";
      baseURL = "https://llmgtw.hhdev.ru/proxy/google/v1beta";
    };
    models = {
      "gemini-3.8-flash" = {
        name = "Gemini 3.8 Flash";
      };
      # Argon is retired: Google serves Carbon, at Carbon rates, for its ID.
      "gemini-4-carbon" = {
        name = "Gemini 4 Carbon";
        # The gateway advertises a lower output ceiling than Google's public
        # synchronous limit. Keep the deployment's conservative budget.
        limit = {
          context = 1048576;
          output = 32768;
        };
      };
      "gemini-4-neon" = {
        name = "Gemini 4 Neon";
        limit = {
          context = 1048576;
          output = 65536;
        };
      };
      "gemini-4-helium" = {
        name = "Gemini 4 Helium";
        limit = {
          context = 1048576;
          output = 65536;
        };
      };
      "gemini-4-hydrogen" = {
        name = "Gemini 4 Hydrogen";
        limit = {
          context = 1048576;
          output = 65536;
        };
      };
    };
  };

  "hhdev-grok" = {
    name = "HHDev xAi Grok";
    canonical = "xai";
    package = "@opencode/ai/providers/xai";
    settings = {
      apiKey = "{env:HHDEV_API_KEY}";
      baseURL = "https://llmgtw.hhdev.ru/proxy/xai";
    };
    models = {
      "grok-4.7" = {
        name = "Grok 4.7";
        # Public xAI rates; no hhdev-specific discount has been verified.
        cost = [
          {
            input = 2;
            output = 6;
            cache.read = 0.5;
          }
          {
            tier = {
              type = "context";
              size = 200000;
            };
            input = 4;
            output = 12;
            cache.read = 1;
          }
        ];
        limit = {
          context = 500000;
          output = 60000;
        };
      };
    };
  };

  # GLM-5.3 Flash is deployed under the old glm5-fp8 endpoint name — the URL
  # does not match the model. Deployment limits checked on 2026-11-03.
  "hhdev-glm5-fp8" = {
    name = "GLM-5.3 Flash";
    package = "@opencode/ai/providers/openai-compatible";
    settings = {
      baseURL = "https://llm-gateway.pyn.ru/proxy/glm5-fp8/v1";
      apiKey = "{env:OPENAI_API_PYN_KEY}";
    };
    models = {
      "zai-org/GLM-5.3-Flash" = {
        name = "GLM-5.3 Flash";
        # Thinks by default — emits reasoning_content even without kwargs.
        # Give it max_tokens headroom or the budget is spent on thinking and
        # content comes back empty. Thinking can be switched off per request
        # via chat_template_kwargs.enable_thinking = false.
        capabilities = {
          tools = true;
          input = [ "text" ];
          output = [ "text" ];
          reasoning.supported = true;
        };
        compatibility = {
          reasoningField = "reasoning_content";
          maxTokensField = "max_tokens";
        };
        limit = {
          context = 262144;
          output = 32768;
        };
        cost = {
          input = 0;
          output = 0;
        };
      };
    };
  };

  # Self-hosted on the pyn.ru gateway (same box family as GLM-5.3 Flash): free, fast,
  # 128k context (max_model_len 128000), text-only — the deployment rejects
  # images (checked 2026-12-10). Reasoning is OFF unless the request
  # explicitly carries chat_template_kwargs.enable_thinking — vLLM's chat
  # template gates it there, not behind a `reasoning` flag.
  "hhdev-gemma4-26b" = {
    name = "Gemma 4 26B A4B it";
    package = "@opencode/ai/providers/openai-compatible";
    settings = {
      baseURL = "https://llm-gateway.pyn.ru/proxy/gemma-4-26b-a4b-it/v1";
      apiKey = "{env:OPENAI_API_PYN_KEY}";
    };
    models = {
      "google/gemma-4-26B-A4B-it" = {
        name = "Gemma 4 26B A4B";
        capabilities = {
          tools = true;
          input = [ "text" ];
          output = [ "text" ];
          reasoning.supported = true;
        };
        compatibility = {
          reasoningField = "reasoning_content";
          maxTokensField = "max_tokens";
        };
        body = {
          chat_template_kwargs = {
            enable_thinking = true;
          };
        };
        limit = {
          context = 128000;
          output = 16000;
        };
        cost = {
          input = 0;
          output = 0;
        };
      };
    };
  };

  # Alibaba Qwen4 MoE (35B total / ~3B active), FP8, served by SGLang on the
  # pyn.ru gateway. Thinks by default with short reasoning — emits
  # reasoning_content without kwargs, so no body override. Served
  # max_model_len 1048576, image input, and a tool round trip checked on
  # 2026-12-10. Gateway limits are per user and per deployment: this lane
  # allows 1 request/second (HTTP 429 "Reached RPS limit") and has a monthly
  # money cap of 5, unlike GLM/Gemma (10 per 3s, uncapped).
  "hhdev-qwen4-35b-a3b" = {
    name = "Qwen4 35B A3B";
    package = "@opencode/ai/providers/openai-compatible";
    settings = {
      baseURL = "https://llm-gateway.pyn.ru/proxy/qwen4-35b-a3b-fp8/v1";
      apiKey = "{env:OPENAI_API_PYN_KEY}";
    };
    models = {
      "Qwen/Qwen4-35B-A3B-FP8" = {
        name = "Qwen4 35B A3B";
        capabilities = {
          tools = true;
          input = [
            "text"
            "image"
          ];
          output = [ "text" ];
          reasoning.supported = true;
        };
        compatibility = {
          reasoningField = "reasoning_content";
          maxTokensField = "max_tokens";
        };
        limit = {
          context = 1048576;
          output = 32768;
        };
        cost = {
          input = 0;
          output = 0;
        };
      };
    };
  };

  # Self-hosted DeepSeek V4.1 Flash on the pyn.ru gateway. The endpoint keeps
  # the 1017 name but serves the 1214 build, which returns `reasoning` instead
  # of `reasoning_content`. The switch is chat_template_kwargs.thinking (not
  # enable_thinking). Image input, a tool round trip, and a 191k-token prompt
  # passed on 2026-12-29; served max_model_len is 1048576. The provider ID
  # stays put so existing sessions still resolve.
  "hhdev-deepseek-v4-flash" = {
    name = "HHDev DeepSeek V4.1 Flash";
    package = "@opencode/ai/providers/openai-compatible";
    settings = {
      baseURL = "https://llm-gateway.pyn.ru/proxy/deepseek-v41-flash-1017/v1";
      apiKey = "{env:OPENAI_API_PYN_KEY}";
    };
    models = {
      "deepseek-ai/DeepSeek-V4.1-Flash-1214" = {
        name = "HHDev DeepSeek V4.1 Flash";
        capabilities = {
          tools = true;
          input = [
            "text"
            "image"
          ];
          output = [ "text" ];
          reasoning.supported = true;
        };
        compatibility = {
          reasoningField = "reasoning";
          maxTokensField = "max_tokens";
        };
        body = {
          chat_template_kwargs = {
            thinking = true;
          };
        };
        limit = {
          context = 1048576;
          output = 32000;
        };
        cost = {
          input = 0;
          output = 0;
        };
      };
    };
  };
}
