// Jenkins declarative pipeline for ShopSphere
//
//   every branch / PR : Checkout -> Lint -> Test
//   main branch       : ... -> Build 7 images -> Push -> Deploy (manual approval) -> Health check
//
// Jenkins requirements
//   * a Docker-capable agent (docker CLI + access to the Docker daemon)
//   * plugins: Pipeline, Docker Pipeline, Credentials Binding, (Multibranch for the `branch` condition)
//   * credentials (Manage Jenkins -> Credentials):
//       registry-creds   "Username with password"  -> user + token/password for REGISTRY below
//       deploy-ssh       "SSH Username with private key" -> the deploy user on your server
//   * the server's host key must already be in the Jenkins user's ~/.ssh/known_hosts
//       (run once on the Jenkins agent:  ssh-keyscan -t ed25519 YOUR_HOST >> ~/.ssh/known_hosts)
//
// EDIT the three values in `environment` below before first run.

pipeline {
  agent any

  options {
    timestamps()
    disableConcurrentBuilds()
    timeout(time: 30, unit: 'MINUTES')
    buildDiscarder(logRotator(numToKeepStr: '20'))
  }

  parameters {
    booleanParam(name: 'DEPLOY', defaultValue: true, description: 'Deploy to production after a successful build on main')
  }

  environment {
    REGISTRY    = 'ghcr.io/your-user'        // or 'docker.io/your-dockerhub-user'
    DEPLOY_HOST = 'your.server.example.com'
    DEPLOY_PATH = '/opt/shopsphere'
    SERVICES    = 'api-gateway user-service product-service cart-service order-service payment-service notification-service'
    TAG         = "${env.GIT_COMMIT ? env.GIT_COMMIT.take(7) : env.BUILD_NUMBER}"
  }

  stages {
    stage('Checkout') {
      steps { checkout scm }
    }

    stage('Lint') {
      agent { docker { image 'node:22-alpine'; reuseNode true } }
      steps { sh 'npm run check' }
    }

    stage('Test') {
      agent { docker { image 'node:22-alpine'; reuseNode true } }
      steps { sh 'npm test' }
    }

    stage('Build images') {
      when { branch 'main' }
      steps {
        script {
          env.SERVICES.split(' ').each { svc ->
            sh "docker build --build-arg SERVICE=${svc} -t ${env.REGISTRY}/shopsphere-${svc}:${env.TAG} -t ${env.REGISTRY}/shopsphere-${svc}:latest ."
          }
        }
      }
    }

    stage('Push images') {
      when { branch 'main' }
      steps {
        withCredentials([usernamePassword(credentialsId: 'registry-creds', usernameVariable: 'REG_USER', passwordVariable: 'REG_PASS')]) {
          sh '''
            echo "$REG_PASS" | docker login "${REGISTRY%%/*}" -u "$REG_USER" --password-stdin
            for svc in $SERVICES; do
              docker push "$REGISTRY/shopsphere-$svc:$TAG"
              docker push "$REGISTRY/shopsphere-$svc:latest"
            done
            docker logout "${REGISTRY%%/*}"
          '''
        }
      }
    }

    stage('Approve production deploy') {
      when { allOf { branch 'main'; expression { params.DEPLOY } } }
      steps {
        timeout(time: 1, unit: 'HOURS') {
          input message: "Deploy ${env.TAG} to ${env.DEPLOY_HOST}?", ok: 'Deploy'
        }
      }
    }

    stage('Deploy') {
      when { allOf { branch 'main'; expression { params.DEPLOY } } }
      steps {
        withCredentials([
          sshUserPrivateKey(credentialsId: 'deploy-ssh', keyFileVariable: 'SSH_KEY', usernameVariable: 'SSH_USER'),
          usernamePassword(credentialsId: 'registry-creds', usernameVariable: 'REG_USER', passwordVariable: 'REG_PASS')
        ]) {
          sh '''
            set -eu
            SSH="ssh -i $SSH_KEY -o StrictHostKeyChecking=yes"
            $SSH "$SSH_USER@$DEPLOY_HOST" "mkdir -p '$DEPLOY_PATH'"
            scp -i "$SSH_KEY" -o StrictHostKeyChecking=yes docker-compose.yml docker-compose.prod.yml "$SSH_USER@$DEPLOY_HOST:$DEPLOY_PATH/"
            # registry password goes over stdin, never on a command line
            echo "$REG_PASS" | $SSH "$SSH_USER@$DEPLOY_HOST" "set -eu
              cd '$DEPLOY_PATH'
              test -f .env || { echo 'ERROR: $DEPLOY_PATH/.env is missing (see README section 10)'; exit 1; }
              docker login '${REGISTRY%%/*}' -u '$REG_USER' --password-stdin
              export REGISTRY='$REGISTRY' TAG='$TAG'
              docker compose -f docker-compose.yml -f docker-compose.prod.yml pull
              docker compose -f docker-compose.yml -f docker-compose.prod.yml up -d --remove-orphans
              docker logout '${REGISTRY%%/*}'
              docker image prune -f >/dev/null"
          '''
        }
      }
    }

    stage('Health check') {
      when { allOf { branch 'main'; expression { params.DEPLOY } } }
      steps {
        withCredentials([sshUserPrivateKey(credentialsId: 'deploy-ssh', keyFileVariable: 'SSH_KEY', usernameVariable: 'SSH_USER')]) {
          sh '''
            for i in $(seq 1 30); do
              if ssh -i "$SSH_KEY" -o StrictHostKeyChecking=yes "$SSH_USER@$DEPLOY_HOST" "curl -fsS http://127.0.0.1:8080/api/health"; then
                echo; echo "Deployment healthy"; exit 0
              fi
              echo "waiting for health ($i/30)..."; sleep 5
            done
            echo "Deployment did not become healthy" >&2
            ssh -i "$SSH_KEY" -o StrictHostKeyChecking=yes "$SSH_USER@$DEPLOY_HOST" "cd '$DEPLOY_PATH' && docker compose ps" || true
            exit 1
          '''
        }
      }
    }
  }

  post {
    always  { sh 'docker image prune -f >/dev/null 2>&1 || true' }
    success { echo "Pipeline succeeded (${env.TAG})" }
    failure { echo 'Pipeline FAILED - check the stage logs above' }
  }
}
