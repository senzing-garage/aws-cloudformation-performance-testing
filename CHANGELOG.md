# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
[markdownlint](https://dlaa.me/markdownlint/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Changed in Unreleased

- All templates read the Senzing license from AWS Secrets Manager.
  The `SenzingLicenseAsBase64` parameter is replaced by `SenzingLicenseSecretArn`.
  To launch or update a stack, first [store the license in a secret](README.md#senzing-license).
- The Senzing engine configuration, which holds the license and the database password,
  is kept in AWS Secrets Manager instead of an AWS Systems Manager parameter and the ECS task definitions.

### Fixed in Unreleased

- All templates launch in AWS accounts that require the `ecs:TagResource` permission to start a tagged task.

## [1.0.1] - yyyy-mm-dd

### Added to 1.0.1

- Thing 3

### Fixed in 1.0.1

- Thing 2

## [1.0.0] - yyyy-mm-dd

### Added to 1.0.0

- Thing 2
- Thing 1
