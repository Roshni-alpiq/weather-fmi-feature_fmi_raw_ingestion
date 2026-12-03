import os
import requests
import subprocess


# GITLAB_REPOSITORY_URL: https://gitlab.com/alpiq_cicd/it_data_system_integration/data-analytics/data-platform/pocs/matejs-include-source
# GITLAB_REF: main
# GITLAB_FILE: hello_world.py
# os.environ['GITLAB_FILE'] = 'hello_world.py'
# os.environ['GITLAB_REF'] = 'main'
# os.environ['MESSAGE'] = 'Hello World from DataOps.Live!'

GITLAB_REF = os.environ['GITLAB_REF']
GITLAB_TOKEN = os.environ['GITLAB_ACCESS_TOKEN']
GITLAB_PROJECT_ID = os.getenv("GITLAB_API_PROVISION_PROJECT_ID", "68195139")
GITLAB_FILE = os.environ['GITLAB_FILE']
GITLAB_API_URL = f"https://gitlab.com/api/v4/projects/{GITLAB_PROJECT_ID}/repository/files/{GITLAB_FILE}/raw?ref={GITLAB_REF}"
LOCAL_GITLAB_FILE = f'{GITLAB_FILE}'


class JobRunGitlabScript:
    def main(self):
        gitlab_api_response = requests.get(
            GITLAB_API_URL, headers={
                "PRIVATE-TOKEN": GITLAB_TOKEN,
                "Content-Type": "application/json",
            }
        )

        if gitlab_api_response.status_code != 200:
            print(f'Error... file {GITLAB_FILE} in gitlab repository does not exist')
            exit(1)

        with open(LOCAL_GITLAB_FILE, 'w+', encoding='utf8') as f:
            f.write(gitlab_api_response.text)
        subprocess.run(["python", LOCAL_GITLAB_FILE]) 


if __name__ == "__main__":
    JobRunGitlabScript().main()
