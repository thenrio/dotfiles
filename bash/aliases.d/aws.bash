# from https://aws.amazon.com/blogs/developer/aws-cli-v2-docker-image/
alias aws='docker run --rm -it -v ~/.aws:/root/.aws -v $(pwd):/aws public.ecr.aws/aws-cli/aws-cli'
