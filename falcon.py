#!/usr/bin/env python3
"""
Falcon Package Manager
A package manager for FPVPE (Falcon PVP Engine) components

Commands:
    falcon init             - Initialize a new FPVPE project
    falcon get <component>  - Install a component
    falcon list             - List installed components
    falcon remove <name>    - Remove a component
    falcon search <query>   - Search for components
    falcon update           - Update all components
    falcon publish          - Publish a component (future)
"""

import os
import sys
import json
import shutil
import argparse
from pathlib import Path
from typing import Dict, List, Optional
import urllib.request
import zipfile

VERSION = "0.1.0"

class Colors:
    """Terminal colors for pretty output"""
    HEADER = '\033[95m'
    BLUE = '\033[94m'
    CYAN = '\033[96m'
    GREEN = '\033[92m'
    YELLOW = '\033[93m'
    RED = '\033[91m'
    END = '\033[0m'
    BOLD = '\033[1m'

def print_success(msg: str):
    print(f"{Colors.GREEN}✓{Colors.END} {msg}")

def print_error(msg: str):
    print(f"{Colors.RED}✗{Colors.END} {msg}", file=sys.stderr)

def print_info(msg: str):
    print(f"{Colors.BLUE}ℹ{Colors.END} {msg}")

def print_warning(msg: str):
    print(f"{Colors.YELLOW}⚠{Colors.END} {msg}")

def print_header(msg: str):
    print(f"\n{Colors.BOLD}{Colors.CYAN}{msg}{Colors.END}\n")


class FalconConfig:
    """Handles falcon.toml configuration files"""
    
    def __init__(self, project_dir: Path):
        self.project_dir = project_dir
        self.config_file = project_dir / "falcon.toml"
        self.config: Dict = {}
    
    def exists(self) -> bool:
        return self.config_file.exists()
    
    def load(self) -> Dict:
        """Load configuration from falcon.toml"""
        if not self.exists():
            return {}
        
        # Simple TOML parser (basic key=value)
        config = {
            "project": {},
            "components": {},
            "config": {}
        }
        
        current_section = None
        
        with open(self.config_file, 'r') as f:
            for line in f:
                line = line.strip()
                if not line or line.startswith('#'):
                    continue
                
                # Section headers
                if line.startswith('[') and line.endswith(']'):
                    current_section = line[1:-1]
                    if current_section not in config:
                        config[current_section] = {}
                    continue
                
                # Key-value pairs
                if '=' in line and current_section:
                    key, value = line.split('=', 1)
                    key = key.strip()
                    value = value.strip().strip('"').strip("'")
                    config[current_section][key] = value
        
        self.config = config
        return config
    
    def save(self):
        """Save configuration to falcon.toml"""
        with open(self.config_file, 'w') as f:
            for section, values in self.config.items():
                f.write(f"[{section}]\n")
                for key, value in values.items():
                    # Quote string values
                    if isinstance(value, str):
                        f.write(f'{key} = "{value}"\n')
                    else:
                        f.write(f'{key} = {value}\n')
                f.write('\n')
    
    def create_default(self, project_name: str):
        """Create a default falcon.toml"""
        self.config = {
            "project": {
                "name": project_name,
                "engine": "FPVPE",
                "version": "1.0.0"
            },
            "components": {},
            "config": {
                "components_dir": "Components"
            }
        }
        self.save()


class ComponentRegistry:
    """Manages the component registry (local and remote)"""
    
    # Official components registry
    OFFICIAL_COMPONENTS = {
        "BasicGUI": {
            "name": "BasicGUI",
            "version": "1.0.0",
            "type": "UI",
            "description": "Essential PVP UI elements (HUD, kill feed, scoreboard)",
            "author": "Official",
            "dependencies": []
        },
        "FPSController": {
            "name": "FPSController",
            "version": "1.0.0",
            "type": "Controller",
            "description": "First-person shooter controller with sprint and crouch",
            "author": "Official",
            "dependencies": []
        },
        "HitscanWeapon": {
            "name": "HitscanWeapon",
            "version": "1.0.0",
            "type": "Weapon",
            "description": "Instant-hit weapon system (rifles, pistols)",
            "author": "Official",
            "dependencies": []
        },
        "TeamDeathmatch": {
            "name": "TeamDeathmatch",
            "version": "1.0.0",
            "type": "GameMode",
            "description": "Team-based deathmatch game mode",
            "author": "Official",
            "dependencies": []
        }
    }
    
    @classmethod
    def search(cls, query: str) -> List[Dict]:
        """Search for components matching query"""
        query = query.lower()
        results = []
        
        for name, info in cls.OFFICIAL_COMPONENTS.items():
            if (query in name.lower() or 
                query in info.get('description', '').lower() or
                query in info.get('type', '').lower()):
                results.append(info)
        
        return results
    
    @classmethod
    def get_component(cls, name: str) -> Optional[Dict]:
        """Get component info by name"""
        return cls.OFFICIAL_COMPONENTS.get(name)
    
    @classmethod
    def list_all(cls) -> List[Dict]:
        """List all available components"""
        return list(cls.OFFICIAL_COMPONENTS.values())


class FalconProject:
    """Manages a Falcon/FPVPE project"""
    
    def __init__(self, project_dir: Path = None):
        self.project_dir = project_dir or Path.cwd()
        self.config = FalconConfig(self.project_dir)
        self.components_dir = self.project_dir / "Components"
        self.lock_file = self.project_dir / "falcon.lock"
    
    def init(self, project_name: str):
        """Initialize a new FPVPE project"""
        print_header("🦅 Initializing Falcon Project")
        
        if self.config.exists():
            print_warning("falcon.toml already exists!")
            return False
        
        # Create project structure
        self.components_dir.mkdir(exist_ok=True)
        (self.components_dir / "Official").mkdir(exist_ok=True)
        (self.components_dir / "Community").mkdir(exist_ok=True)
        
        # Create config
        self.config.create_default(project_name)
        print_success(f"Created falcon.toml for project '{project_name}'")
        
        # Create basic directory structure
        print_info("Creating project structure...")
        dirs = ["Core", "Examples"]
        for d in dirs:
            (self.project_dir / d).mkdir(exist_ok=True)
        
        print_success("Project initialized!")
        print_info(f"Project directory: {self.project_dir}")
        print_info("Next steps:")
        print(f"  1. falcon get BasicGUI")
        print(f"  2. Add components to your game")
        print(f"  3. Configure in falcon.toml")
        
        return True
    
    def install_component(self, component_name: str):
        """Install a component"""
        print_header(f"📦 Installing {component_name}")
        
        # Check if project is initialized
        if not self.config.exists():
            print_error("Not a Falcon project! Run 'falcon init' first.")
            return False
        
        # Get component info
        component_info = ComponentRegistry.get_component(component_name)
        if not component_info:
            print_error(f"Component '{component_name}' not found!")
            print_info("Run 'falcon search <query>' to find components")
            return False
        
        # Check if already installed
        self.config.load()
        if component_name in self.config.config.get("components", {}):
            print_warning(f"{component_name} is already installed!")
            return False
        
        # Install dependencies first
        for dep in component_info.get('dependencies', []):
            if dep not in self.config.config.get("components", {}):
                print_info(f"Installing dependency: {dep}")
                self.install_component(dep)
        
        # Determine install path
        author = component_info.get('author', 'Community')
        install_dir = self.components_dir / author
        install_dir.mkdir(exist_ok=True)
        
        # Create component file (placeholder - in real version would download)
        component_file = install_dir / f"{component_name}.lua"
        
        # Generate component template
        template = self._generate_component_template(component_info)
        component_file.write_text(template)
        
        # Update config
        version = component_info.get('version', '1.0.0')
        self.config.config['components'][component_name] = f"{author}/{component_name}@{version}"
        self.config.save()
        
        print_success(f"Installed {component_name}@{version}")
        print_info(f"Location: {component_file.relative_to(self.project_dir)}")
        
        return True
    
    def _generate_component_template(self, component_info: Dict) -> str:
        """Generate a Lua component template"""
        name = component_info['name']
        version = component_info['version']
        comp_type = component_info['type']
        
        template = f'''--[[
	{name} - FPVPE Component
	Version: {version}
	Type: {comp_type}
	Description: {component_info.get('description', '')}
	
	This is a placeholder template.
	In a full implementation, this would be the actual component code.
]]

local {name} = {{
	Name = "{name}",
	Version = "{version}",
	Type = "{comp_type}",
	Dependencies = {{}},
}}

function {name}:Initialize(config)
	print("[{name}] Initialized")
	self.config = config or {{}}
end

function {name}:Start()
	print("[{name}] Started")
end

function {name}:Cleanup()
	print("[{name}] Cleaned up")
end

return {name}
'''
        return template
    
    def list_installed(self):
        """List all installed components"""
        print_header("📋 Installed Components")
        
        if not self.config.exists():
            print_error("Not a Falcon project!")
            return
        
        self.config.load()
        components = self.config.config.get('components', {})
        
        if not components:
            print_info("No components installed yet.")
            print_info("Run 'falcon get <component>' to install components")
            return
        
        for name, location in components.items():
            component_info = ComponentRegistry.get_component(name)
            desc = component_info.get('description', 'No description') if component_info else 'Unknown'
            print(f"  • {Colors.BOLD}{name}{Colors.END} ({location})")
            print(f"    {desc}")
    
    def remove_component(self, component_name: str):
        """Remove a component"""
        print_header(f"🗑️  Removing {component_name}")
        
        if not self.config.exists():
            print_error("Not a Falcon project!")
            return False
        
        self.config.load()
        components = self.config.config.get('components', {})
        
        if component_name not in components:
            print_error(f"{component_name} is not installed!")
            return False
        
        # Get location and remove file
        location = components[component_name]
        component_file = self.project_dir / "Components" / f"{location.split('@')[0]}.lua"
        
        if component_file.exists():
            component_file.unlink()
        
        # Remove from config
        del self.config.config['components'][component_name]
        self.config.save()
        
        print_success(f"Removed {component_name}")
        return True
    
    def search_components(self, query: str):
        """Search for components"""
        print_header(f"🔍 Searching for '{query}'")
        
        results = ComponentRegistry.search(query)
        
        if not results:
            print_info("No components found")
            return
        
        for component in results:
            name = component['name']
            version = component['version']
            comp_type = component['type']
            desc = component.get('description', 'No description')
            author = component.get('author', 'Unknown')
            
            print(f"\n  {Colors.BOLD}{Colors.CYAN}{name}{Colors.END} v{version}")
            print(f"  Type: {comp_type} | Author: {author}")
            print(f"  {desc}")
            print(f"  Install: {Colors.GREEN}falcon get {name}{Colors.END}")
        
        print()


def main():
    """Main CLI entry point"""
    parser = argparse.ArgumentParser(
        description="Falcon - Package Manager for FPVPE",
        formatter_class=argparse.RawDescriptionHelpFormatter
    )
    
    parser.add_argument('--version', action='version', version=f'Falcon {VERSION}')
    
    subparsers = parser.add_subparsers(dest='command', help='Available commands')
    
    # Init command
    init_parser = subparsers.add_parser('init', help='Initialize a new FPVPE project')
    init_parser.add_argument('name', nargs='?', default='MyPVPGame', help='Project name')
    
    # Get command
    get_parser = subparsers.add_parser('get', help='Install a component')
    get_parser.add_argument('component', help='Component name to install')
    
    # List command
    subparsers.add_parser('list', help='List installed components')
    
    # Remove command
    remove_parser = subparsers.add_parser('remove', help='Remove a component')
    remove_parser.add_argument('component', help='Component name to remove')
    
    # Search command
    search_parser = subparsers.add_parser('search', help='Search for components')
    search_parser.add_argument('query', help='Search query')
    
    # Update command
    subparsers.add_parser('update', help='Update all components (coming soon)')
    
    args = parser.parse_args()
    
    if not args.command:
        parser.print_help()
        return
    
    project = FalconProject()
    
    try:
        if args.command == 'init':
            project.init(args.name)
        
        elif args.command == 'get':
            project.install_component(args.component)
        
        elif args.command == 'list':
            project.list_installed()
        
        elif args.command == 'remove':
            project.remove_component(args.component)
        
        elif args.command == 'search':
            project.search_components(args.query)
        
        elif args.command == 'update':
            print_warning("Update functionality coming soon!")
        
    except KeyboardInterrupt:
        print("\n\nAborted.")
        sys.exit(1)
    except Exception as e:
        print_error(f"Error: {e}")
        sys.exit(1)


if __name__ == '__main__':
    main()
