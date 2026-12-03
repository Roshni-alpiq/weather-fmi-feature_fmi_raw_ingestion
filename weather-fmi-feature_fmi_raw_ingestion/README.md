# Overview

This project was created from the DataOps template project https://app.dataops.live/alpiq/reference-and-templates/alpiq-template-project

Every Alpiq DataOps project should be created from available Alpiq template. Even if project seems like it has few files, do **NOT** get fooled! This project is making a reference to Alpiq Reference project, which in turn references Base Reference project from DataOps Live. **Even if this project has only few files, inheritance logic running behind the scenes can be very complex!**

## How to contribute

Official docs can be found here: https://docs.dataops.live/docs/develop-development-principles/

In quick summary, follow these steps: 

1. In root folder, add `<something>-ci.yaml` files. Each one represents a single pipeline.
2. General configuration for all pipelines shoul be at `pipelines/includes/config/`.
3. Any new custom configs should be also referenced in `bootstrap.yml` file.
4. Every pipeline should be composed of stages (each one contains steps). Configure them for your `stages.yml`.
5. Every pipeline should be composed of steps. Add config for every step into `pipelines/includes/local_includes/<filename>`.
6. If job is a python script with custom logic, put script files into `/scripts`. Check out an example script, which is a separate step in a pipeline.
7. Set env variables in `pipelines/includes/config/variables.yml`

### Keep in mind

During development, devs should be keen on creating changes, which would mistakenly override parent reference project files or variables, as this may heavily alter pipeline output.

## Useful Links

* [DataOps cheat sheet](https://docs.dataops.live/docs/cheat-sheet/)
* [How we do branching](https://docs.dataops.live/docs/environment-management/branching-strategies/)
* [DataOps best practices](https://docs.dataops.live/docs/support/faqs/best-practices/)
* [How to write good data tests](https://docs.dataops.live/docs/support/faqs/best-practices/)
