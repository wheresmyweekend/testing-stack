#!/usr/bin/env python3
"""
Configuration generator for DC Network Monitoring Stack
Converts monitoring.ini to tool-specific configuration files
"""

import configparser
import os
import yaml
import json
from pathlib import Path

def load_config():
    config = configparser.ConfigParser()
    config.read('config/monitoring.ini')
    return config

def generate_prometheus_config(config):
    endpoints = dict(config['endpoints'])
    ping_interval = config['general']['ping_interval']
    snmp_interval = config['general']['snmp_interval']
    scrape_configs = [
        {
            'job_name': 'prometheus',
            'static_configs': [{'targets': ['localhost:9090']}]
        },
        {
            'job_name': 'blackbox-ping',
            'metrics_path': '/probe',
            'params': {'module': ['icmp']},
            'static_configs': [{'targets': list(endpoints.values())}],
            'relabel_configs': [
                {
                    'source_labels': ['__address__'],
                    'target_label': '__param_target'
                },
                {
                    'source_labels': ['__param_target'],
                    'target_label': 'instance'
                },
                {
                    'target_label': '__address__',
                    'replacement': 'blackbox-exporter:9115'
                }
            ],
            'scrape_interval': f'{ping_interval}s'
        },
        {
            'job_name': 'snmp-bandwidth',
            'static_configs': [{'targets': list(endpoints.values())}],
            'metrics_path': '/snmp',
            'params': {
                'module': ['if_mib'],
                'auth': [config['snmp']['community']]
            },
            'relabel_configs': [
                {
                    'source_labels': ['__address__'],
                    'target_label': '__param_target'
                },
                {
                    'source_labels': ['__param_target'],
                    'target_label': 'instance'
                },
                {
                    'target_label': '__address__',
                    'replacement': 'snmp-exporter:9116'
                }
            ],
            'scrape_interval': f'{snmp_interval}s'
        }
    ]
    
    prometheus_config = {
        'global': {
            'scrape_interval': '15s',
            'evaluation_interval': '15s'
        },
        'rule_files': ['rules/*.yml'],
        'alerting': {
            'alertmanagers': [
                {
                    'static_configs': [{'targets': ['alertmanager:9093']}]
                }
            ]
        },
        'scrape_configs': scrape_configs
    }
    
    os.makedirs('config/prometheus', exist_ok=True)
    
    with open('config/prometheus/prometheus.yml', 'w') as f:
        yaml.dump(prometheus_config, f, default_flow_style=False)
    
    print("Generated config/prometheus/prometheus.yml")

def generate_blackbox_config(config):
    blackbox_config = {
        'modules': {
            'icmp': {
                'prober': 'icmp',
                'timeout': '5s',
                'icmp': {
                    'preferred_ip_protocol': 'ip4'
                }
            },
            'http_2xx': {
                'prober': 'http',
                'timeout': '5s',
                'http': {
                    'preferred_ip_protocol': 'ip4'
                }
            },
            'tcp_connect': {
                'prober': 'tcp',
                'timeout': '5s'
            }
        }
    }
    
    os.makedirs('config/blackbox', exist_ok=True)
    
    with open('config/blackbox/blackbox.yml', 'w') as f:
        yaml.dump(blackbox_config, f, default_flow_style=False)
    
    print("Generated config/blackbox/blackbox.yml")

def generate_snmp_config(config):
    snmp_config = {
        'if_mib': {
            'walk': [
                '1.3.6.1.2.1.2.2.1.2',
                '1.3.6.1.2.1.2.2.1.3',
                '1.3.6.1.2.1.2.2.1.5',
                '1.3.6.1.2.1.2.2.1.8',
                '1.3.6.1.2.1.2.2.1.10',
                '1.3.6.1.2.1.2.2.1.16',
                '1.3.6.1.2.1.2.2.1.11',
                '1.3.6.1.2.1.2.2.1.17',
                '1.3.6.1.2.1.2.2.1.13',
                '1.3.6.1.2.1.2.2.1.19',
                '1.3.6.1.2.1.2.2.1.14',
                '1.3.6.1.2.1.2.2.1.20'
            ],
            'metrics': [
                {
                    'name': 'ifInOctets',
                    'oid': '1.3.6.1.2.1.2.2.1.10',
                    'type': 'counter',
                    'help': 'The total number of octets received on the interface'
                },
                {
                    'name': 'ifOutOctets',
                    'oid': '1.3.6.1.2.1.2.2.1.16',
                    'type': 'counter',
                    'help': 'The total number of octets transmitted out of the interface'
                }
            ]
        }
    }
    
    os.makedirs('config/snmp', exist_ok=True)
    
    with open('config/snmp/snmp.yml', 'w') as f:
        yaml.dump(snmp_config, f, default_flow_style=False)
    
    print("Generated config/snmp/snmp.yml")

def generate_alertmanager_config(config):
    alerting_enabled = config.getboolean('alerting', 'enabled', fallback=False)
    
    if alerting_enabled:
        smtp_config = {
            'smtp_smarthost': f"{config['alerting']['smtp_server']}:{config['alerting']['smtp_port']}",
            'smtp_from': config['alerting']['from_email'],
            'smtp_auth_username': config['alerting']['smtp_username'],
            'smtp_auth_password': config['alerting']['smtp_password']
        }
        
        receivers = [
            {
                'name': 'network-alerts',
                'email_configs': [
                    {
                        'to': email.strip(),
                        'subject': 'Network Alert: {{ .GroupLabels.alertname }}',
                        'body': '''
Alert: {{ .GroupLabels.alertname }}
Instance: {{ .GroupLabels.instance }}
Severity: {{ .GroupLabels.severity }}
Description: {{ .CommonAnnotations.description }}
                        '''
                    } for email in config['alerting']['to_emails'].split(',')
                ]
            }
        ]
    else:
        smtp_config = {}
        receivers = [{'name': 'null'}]
    
    alertmanager_config = {
        'global': smtp_config,
        'route': {
            'group_by': ['alertname'],
            'group_wait': '10s',
            'group_interval': '10s',
            'repeat_interval': '1h',
            'receiver': 'network-alerts' if alerting_enabled else 'null'
        },
        'receivers': receivers
    }
    
    os.makedirs('config/alertmanager', exist_ok=True)
    
    with open('config/alertmanager/alertmanager.yml', 'w') as f:
        yaml.dump(alertmanager_config, f, default_flow_style=False)
    
    print("Generated config/alertmanager/alertmanager.yml")

def generate_nginx_config(config):
    nginx_config = '''
events {
    worker_connections 1024;
}

http {
    include       /etc/nginx/mime.types;
    default_type  application/octet-stream;
    
    sendfile        on;
    keepalive_timeout  65;
    
    server {
        listen       80;
        server_name  localhost;
        
        location / {
            root   /usr/share/nginx/html;
            index  index.html index.htm;
            autoindex on;
            autoindex_exact_size off;
            autoindex_localtime on;
        }
        
        location /data/ {
            alias /usr/share/nginx/html/data/;
            autoindex on;
            autoindex_exact_size off;
            autoindex_localtime on;
        }
        
        location /exports/ {
            alias /usr/share/nginx/html/exports/;
            autoindex on;
            autoindex_exact_size off;
            autoindex_localtime on;
        }
        
        location /config/ {
            alias /usr/share/nginx/html/config/;
            autoindex on;
            autoindex_exact_size off;
            autoindex_localtime on;
        }
        
        error_page   500 502 503 504  /50x.html;
        location = /50x.html {
            root   /usr/share/nginx/html;
        }
    }
}
'''
    
    os.makedirs('config/nginx', exist_ok=True)
    
    with open('config/nginx/nginx.conf', 'w') as f:
        f.write(nginx_config)
    
    print("Generated config/nginx/nginx.conf")

def generate_grafana_provisioning(config):
    datasource_config = {
        'apiVersion': 1,
        'datasources': [
            {
                'name': 'Prometheus',
                'type': 'prometheus',
                'access': 'proxy',
                'url': 'http://prometheus:9090',
                'isDefault': True
            }
        ]
    }
    
    dashboard_config = {
        'apiVersion': 1,
        'providers': [
            {
                'name': 'default',
                'orgId': 1,
                'folder': '',
                'type': 'file',
                'disableDeletion': False,
                'updateIntervalSeconds': 10,
                'allowUiUpdates': True,
                'options': {
                    'path': '/var/lib/grafana/dashboards'
                }
            }
        ]
    }
    
    os.makedirs('config/grafana/provisioning/datasources', exist_ok=True)
    os.makedirs('config/grafana/provisioning/dashboards', exist_ok=True)
    os.makedirs('config/grafana/dashboards', exist_ok=True)
    
    with open('config/grafana/provisioning/datasources/prometheus.yml', 'w') as f:
        yaml.dump(datasource_config, f, default_flow_style=False)
    
    with open('config/grafana/provisioning/dashboards/default.yml', 'w') as f:
        yaml.dump(dashboard_config, f, default_flow_style=False)
    
    print("Generated Grafana provisioning configuration")

def create_directories():
    directories = [
        'data/prometheus',
        'data/grafana',
        'data/alertmanager',
        'exports/iperf-results',
        'exports/metrics-exports',
        'exports/reports'
    ]
    
    for directory in directories:
        os.makedirs(directory, exist_ok=True)
    
    print("Created data directories")

def main():
    print("Generating monitoring stack configurations...")
    
    config = load_config()
    create_directories()
    generate_prometheus_config(config)
    generate_blackbox_config(config)
    generate_snmp_config(config)
    generate_alertmanager_config(config)
    generate_nginx_config(config)
    generate_grafana_provisioning(config)
    
    print("\nConfiguration generation complete!")
    print("You can now run: docker-compose up -d")

if __name__ == '__main__':
    main()
