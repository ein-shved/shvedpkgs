{ lib, pkgsUnstable }:
pkgsUnstable.python3Packages.overrideScope (
  final: prev: {
    # Atlassian and FastMCP use the MCP 1.x API. Keep the application-specific
    # dependency versions here until the pinned nixpkgs supplies them.
    mcp = prev.mcp_1.overridePythonAttrs {
      version = "1.29.1";
      src = pkgsUnstable.fetchPypi {
        pname = "mcp";
        version = "1.29.1";
        hash = "sha256-GWe6TDFfejdRRiCZSfRZUNGLDv0vkT1880ALxyPuXwQ=";
      };
      env.UV_DYNAMIC_VERSIONING_BYPASS = "1.29.1";
      doCheck = false;
    };

    fakeredis = prev.fakeredis.overridePythonAttrs {
      version = "2.34.0";
      src = pkgsUnstable.fetchPypi {
        pname = "fakeredis";
        version = "2.34.0";
        hash = "sha256-crxRp6s5vt9QBPDPG1IGgiYZwb6MJlf9h40fQlAlbFc=";
      };
      doCheck = false;
    };

    pymdown-extensions = prev.pymdown-extensions.overridePythonAttrs {
      version = "12.0";
      src = pkgsUnstable.fetchPypi {
        pname = "pymdown_extensions";
        version = "12.0";
        hash = "sha256-0AsyvgJxVna/7JGDNxko0dtE4c1Y2+t2x/J9n3JoIDk=";
      };
    };

    markdown-to-confluence = final.buildPythonPackage {
      pname = "markdown-to-confluence";
      version = "0.6.0";
      pyproject = true;
      src = pkgsUnstable.fetchPypi {
        pname = "markdown_to_confluence";
        version = "0.6.0";
        hash = "sha256-+CGkMVdpxhUrCoCYj0mXyB2rshPagw5qIQtay6pCgiU=";
      };
      build-system = [ final.setuptools ];
      dependencies = with final; [
        cattrs
        lxml
        markdown
        orjson
        pymdown-extensions
        pyyaml
        requests
        truststore
      ];
      pythonImportsCheck = [ "md2conf.converter" ];
      meta = {
        description = "Convert Markdown to Confluence storage format";
        homepage = "https://github.com/hunyadi/md2conf";
        license = lib.licenses.mit;
      };
    };
  }
)
