module ProjectsHelper
  def project_audience(project)
    project.all_access? ? "Everyone in #{project.account.name}" : "Only people who are invited"
  end

  def project_role(project, person)
    [ person.role_name, ("started the project" if person == project.creator) ].compact.join(" · ")
  end

  def project_icon(project)
    if project.hq? then :building
    elsif project.invite_only? then :lock
    else :folder
    end
  end
end
