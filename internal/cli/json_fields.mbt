// Command metadata adapted from cli/cli v2.102.0.
// Copyright (c) 2019 GitHub Inc. See LICENSE.gh.txt.

///|
fn json_fields(path : String) -> Array[String]? {
  let names = match path {
    "codespace ports" => "browseUrl,label,sourcePort,visibility"
    "auth status" => "hosts"
    "codespace list" =>
      "createdAt,displayName,gitStatus,lastUsedAt,machineName,name,owner,repository,state,vscsTarget"
    "codespace view" =>
      "billableOwner,createdAt,devcontainerPath,displayName,environmentId,gitStatus,idleTimeoutMinutes,lastUsedAt,location,machineDisplayName,machineName,name,owner,prebuild,recentFolders,repository,retentionExpiresAt,retentionPeriodDays,state,vscsTarget"
    "discussion list" =>
      "answerChosenAt,answerChosenBy,answered,author,body,category,closed,closedAt,createdAt,id,labels,locked,number,stateReason,title,updatedAt,url"
    "discussion view" =>
      "answerChosenAt,answerChosenBy,answered,author,body,category,closed,closedAt,comments,createdAt,id,labels,locked,number,reactionGroups,state,stateReason,title,updatedAt,url"
    "issue list" | "issue status" | "issue view" =>
      "assignees,author,blockedBy,blocking,body,closed,closedAt,closedByPullRequestsReferences,comments,createdAt,id,isPinned,issueType,labels,milestone,number,parent,projectCards,projectItems,reactionGroups,state,stateReason,subIssues,subIssuesSummary,title,updatedAt,url"
    "pr list" | "pr status" | "pr view" =>
      "additions,assignees,author,autoMergeRequest,baseRefName,baseRefOid,body,changedFiles,closed,closedAt,closingIssuesReferences,comments,commits,createdAt,deletions,files,fullDatabaseId,headRefName,headRefOid,headRepository,headRepositoryOwner,id,isCrossRepository,isDraft,labels,latestReviews,maintainerCanModify,mergeCommit,mergeStateStatus,mergeable,mergedAt,mergedBy,milestone,number,potentialMergeCommit,projectCards,projectItems,reactionGroups,reviewDecision,reviewRequests,reviews,state,statusCheckRollup,title,updatedAt,url"
    "pr checks" =>
      "bucket,completedAt,description,event,link,name,startedAt,state,workflow"
    "release list" =>
      "createdAt,isDraft,isImmutable,isLatest,isPrerelease,name,publishedAt,tagName"
    "release view" =>
      "apiUrl,assets,author,body,createdAt,databaseId,id,isDraft,isImmutable,isPrerelease,name,publishedAt,tagName,tarballUrl,targetCommitish,uploadUrl,url,zipballUrl"
    "repo list" | "repo view" =>
      "archivedAt,assignableUsers,codeOfConduct,contactLinks,createdAt,defaultBranchRef,deleteBranchOnMerge,description,diskUsage,forkCount,fundingLinks,hasDiscussionsEnabled,hasIssuesEnabled,hasProjectsEnabled,hasWikiEnabled,homepageUrl,id,isArchived,isBlankIssuesEnabled,isEmpty,isFork,isInOrganization,isMirror,isPrivate,isSecurityPolicyEnabled,isTemplate,isUserConfigurationRepository,issueTemplates,issues,labels,languages,latestRelease,licenseInfo,mentionableUsers,mergeCommitAllowed,milestones,mirrorUrl,name,nameWithOwner,openGraphImageUrl,owner,parent,primaryLanguage,projects,projectsV2,pullRequestTemplates,pullRequests,pushedAt,rebaseMergeAllowed,repositoryTopics,securityPolicyUrl,squashMergeAllowed,sshUrl,stargazerCount,templateRepository,updatedAt,url,usesCustomOpenGraphImage,viewerCanAdminister,viewerDefaultCommitEmail,viewerDefaultMergeMethod,viewerHasStarred,viewerPermission,viewerPossibleCommitEmails,viewerSubscription,visibility,watchers"
    "repo read-dir" =>
      "gitSHA,gitType,mode,modeOctal,name,nameRaw,path,pathRaw,size,submodule,type"
    "repo read-file" =>
      "content,downloadUrl,encoding,gitSHA,gitUrl,htmlUrl,name,path,size,type,url"
    "skill list" => "agentHosts,path,pinned,scope,skillName,sourceURL,version"
    "skill search" => "description,namespace,path,repo,skillName,stars"
    "cache list" => "createdAt,id,key,lastAccessedAt,ref,sizeInBytes,version"
    "run list" =>
      "attempt,conclusion,createdAt,databaseId,displayTitle,event,headBranch,headSha,name,number,startedAt,status,updatedAt,url,workflowDatabaseId,workflowName"
    "run view" =>
      "attempt,conclusion,createdAt,databaseId,displayTitle,event,headBranch,headSha,jobs,name,number,startedAt,status,updatedAt,url,workflowDatabaseId,workflowName"
    "workflow list" => "id,name,path,state"
    "agent-task list" | "agent-task view" =>
      "completedAt,createdAt,id,name,pullRequestNumber,pullRequestState,pullRequestTitle,pullRequestUrl,repository,state,updatedAt,user"
    "extension search" | "search repos" =>
      "createdAt,defaultBranch,description,forksCount,fullName,hasDownloads,hasIssues,hasPages,hasProjects,hasWiki,homepage,id,isArchived,isDisabled,isFork,isPrivate,language,license,name,openIssuesCount,owner,pushedAt,size,stargazersCount,updatedAt,url,visibility,watchersCount"
    "label list" =>
      "color,createdAt,description,id,isDefault,name,updatedAt,url"
    "search code" => "path,repository,sha,textMatches,url"
    "search commits" => "author,commit,committer,id,parents,repository,sha,url"
    "search issues" =>
      "assignees,author,authorAssociation,body,closedAt,commentsCount,createdAt,id,isLocked,isPullRequest,labels,number,repository,state,title,updatedAt,url"
    "search prs" =>
      "assignees,author,authorAssociation,body,closedAt,commentsCount,createdAt,id,isDraft,isLocked,isPullRequest,labels,number,repository,state,title,updatedAt,url"
    "secret list" =>
      "name,numSelectedRepos,selectedReposURL,updatedAt,visibility"
    "variable get" | "variable list" =>
      "createdAt,name,numSelectedRepos,selectedReposURL,updatedAt,value,visibility"
    "repo autolink list" | "repo autolink view" =>
      "id,isAlphanumeric,keyPrefix,urlTemplate"
    "repo deploy-key list" => "createdAt,id,key,readOnly,title"
    _ => return None
  }
  Some(names.split(",").map(s => s.to_owned()).collect())
}
