@Library('homelab') _

pipeline {
  agent none
  options {
    timeout(time: 10, unit: 'MINUTES')
    disableConcurrentBuilds()
  }
  parameters {
    string(name: 'REGISTRY', description: 'Harbor registry host')
    string(name: 'HARBOR_PROJECT', description: 'Harbor project name')
    string(name: 'HARBOR_CRED_ID', description: 'Jenkins credential ID for Harbor push')
  }
  environment {
    IMAGE = "${params.REGISTRY}/${params.HARBOR_PROJECT}/r-assist"
  }
  stages {
    stage('verify') {
      agent { label 'go' }
      stages {
        stage('install') {
          steps {
            container('go') {
              sh 'go mod download'
            }
          }
        }
        stage('lint') {
          steps {
            container('go') {
              sh 'go vet ./...'
            }
          }
        }
      }
    }
    stage('ci') {
      agent { label 'buildah' }
      stages {
        stage('resolve tag') {
          steps {
            script {
              env.TAG = (env.GIT_COMMIT ?: '').take(7) ?: 'latest'
            }
          }
        }
        stage('build image & push') {
          steps {
            container('buildah') {
              script {
                buildImage(
                  dockerFilePath: "./Dockerfile",
                  context: '.',
                  imageName: 'r-assist',
                  tag: env.TAG,
                  registryHost: params.REGISTRY,
                  registryProject: params.HARBOR_PROJECT,
                )
              }
            }
          }
        }
      }
    }
  }
}
