# All stacks keep state in the bootstrap bucket (us-east-1, regardless of where the
# cluster runs). CI adds bucket (vars.TF_STATE_BUCKET) and key = dev/<stack>.tfstate.
region       = "us-east-1"
encrypt      = true
use_lockfile = true
