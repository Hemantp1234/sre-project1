terraform  {
  required_version = "~>1.14" //version of terraform inside my mac

  backend "s3" {
    bucket         = "terraform-state-hemantpatil-123456789" 
    key            = "sre-project/terraform.tfstate"
    region         = "ap-south-1"       
    dynamodb_table = "terraform_state_lock"  
    encrypt        = true
  }

  required_providers {
    aws = {
        source  = "hashicorp/aws"
        version = "~> 6.0" //latest version of aws provider
    }
  }
}
  
provider "aws" {
  region = "ap-south-1" //region where i want to create my resources
}

resource "aws_s3_bucket" "terraform_state" {
    bucket = "terraform-state-hemantpatil-123456789" //name of the s3 bucket where i want to store my terraform state file
    
    lifecycle {
      prevent_destroy = true 
    }

    tags = {
      name = "Terraform state bucket"
    }
  
}

resource "aws_s3_bucket_versioning" "versioning" {
  bucket = aws_s3_bucket.terraform_state.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_dynamodb_table" "terraform_lock" {
    name = "terraform_state_lock"
    billing_mode = "PAY_PER_REQUEST"
    hash_key = "LockID"

    attribute {
        name = "LockID"
        type = "S"
    }

    tags = {
      name = "Terraform state lock table"
    }
}



# 1. THE SCANNER: Go to the internet and get GitHub's current security certificate.
data "tls_certificate" "github" {
  url = "https://token.actions.githubusercontent.com/.well-known/openid-configuration"
}

# 2. THE TRUST CENTER: Tell AWS IAM to recognize GitHub as a valid login source.
resource "aws_iam_openid_connect_provider" "github" {
  url             = "https://token.actions.githubusercontent.com"
  client_id_list  = ["sts.amazonaws.com"] # The standard "Audience" for AWS
  
  # Use the thumbprint we just fetched automatically
  thumbprint_list = [data.tls_certificate.github.certificates[0].sha1_fingerprint]
}


# 1. THE UNIFORM: Create the Role that GitHub will "assume"
resource "aws_iam_role" "github_actions_role" {
  name = "GitHubActionsTerraformRole"

  # 2. THE TRUST POLICY: The logic that checks the "ID Card" at the gate
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRoleWithWebIdentity" # Allows login via GitHub Token
        Effect = "Allow"
        Principal = {
          Federated = aws_iam_openid_connect_provider.github.arn
        }
        Condition = {
          StringLike = {
            # THE LOCK: Replace 'YOUR_USERNAME' with your actual GitHub handle
            "token.actions.githubusercontent.com:sub": "repo:Hemantp1234/sre-project1:*"
          }
        }
      }
    ]
  })
}

# 3. THE PERMISSIONS: Give this role the "Master Keys" (Admin Access)
resource "aws_iam_role_policy_attachment" "admin_access" {
  role       = aws_iam_role.github_actions_role.name
  policy_arn = "arn:aws:iam::aws:policy/AdministratorAccess"
}

# 4. THE OUTPUT: Print the ARN so you can use it in GitHub Actions later
output "github_role_arn" {
  value = aws_iam_role.github_actions_role.arn
}

resource "aws_key_pair" "deployer" {
  key_name   = "sre-project-key"
  public_key = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIA5b4UiDxZlMZt+xFyvfUfpWnx8jSwqmvJeXwoRLddPW hemantpatil@Hemants-MacBook-Air.local"
}

# 1. First, tell Terraform to find your Default VPC
data "aws_vpc" "default" {
  default = true
}

# 2. Define the Security Group (The resource that was missing!)
resource "aws_security_group" "allow_ssh" {
  name        = "allow_ssh_access"
  description = "Allow SSH inbound traffic"
  vpc_id      = data.aws_vpc.default.id # This links it to the Default VPC

  ingress {
    description = "SSH from anywhere"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"] 
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "allow_ssh"
  }
}

# 1. Search for the latest Amazon Linux 2023 AMI
data "aws_ami" "amazon_linux_2023" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-2023*-kernel-6.1-x86_64"]
  }
}

# 2. Launch the EC2 Instance
resource "aws_instance" "sre_server" {
  ami           = data.aws_ami.amazon_linux_2023.id
  instance_type = "t3.micro" # Free-tier eligible

  # Attach the SSH Key from Task 2.1
  key_name      = aws_key_pair.deployer.key_name

  # Attach the Security Group from Task 2.2
  vpc_security_group_ids = [aws_security_group.allow_ssh.id]

  # Tagging is essential for SREs to track resources
  tags = {
    Name        = "SRE-Project-Server"
    Environment = "Dev"
    ManagedBy   = "Terraform"
  }
}

# 3. Output the Public IP so you can SSH into it later
output "instance_public_ip" {
  value = aws_instance.sre_server.public_ip
}