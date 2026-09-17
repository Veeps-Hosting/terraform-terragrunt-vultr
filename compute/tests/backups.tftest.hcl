mock_provider "vultr" {
  mock_resource "vultr_instance" {
    defaults = {
      main_ip    = "192.0.2.10"
      v6_main_ip = "2001:db8::10"
    }
  }
  mock_data "vultr_ssh_key" {
    defaults = {
      id = "mock-ssh-key-id"
    }
  }
  mock_data "vultr_startup_script" {
    defaults = {
      id = "mock-script-id"
    }
  }
  mock_data "vultr_firewall_group" {
    defaults = {
      id = "mock-fw-id"
    }
  }
}

variables {
  hostname = "testhost"
  domain   = "syd3-veepshosting.net"
  ssh_key  = "grant"
}

run "default_sends_backup_schedule" {
  command = plan

  assert {
    condition     = vultr_instance.server.backups == "enabled"
    error_message = "backups must default to enabled"
  }

  assert {
    condition     = length(vultr_instance.server.backups_schedule) == 1
    error_message = "backups_schedule must be sent when backups are enabled"
  }

  assert {
    condition     = vultr_instance.server.backups_schedule[0].hour == 22 && vultr_instance.server.backups_schedule[0].type == "daily_alt_odd"
    error_message = "backups_schedule must keep the default hour and type"
  }

  assert {
    condition     = vultr_instance.server.backups_schedule[0].dow == 0
    error_message = "backups_schedule dow must default to 0"
  }
}

run "disabled_sends_no_backup_schedule" {
  command = plan

  variables {
    backups = "disabled"
    plan    = "vx1-m-16c-128g-960s"
  }

  assert {
    condition     = vultr_instance.server.backups == "disabled"
    error_message = "backups must be disabled"
  }

  assert {
    condition     = length(vultr_instance.server.backups_schedule) == 0
    error_message = "backups_schedule must be absent when backups are disabled"
  }
}

run "weekly_sends_day_of_week" {
  command = plan

  variables {
    backups_schedule_type = "weekly"
    backups_schedule_hour = 8
    backups_schedule_dow  = 5
  }

  assert {
    condition     = vultr_instance.server.backups_schedule[0].type == "weekly" && vultr_instance.server.backups_schedule[0].dow == 5
    error_message = "a weekly schedule must send the chosen day of week"
  }
}
