# What a page is about goes by the controller's name: @leaflet in LeafletsController, @ledger in LedgerController.
module Named
  private
    def named_record = instance_variable_get("@#{controller_name.singularize}")
    def named_by_action = instance_variable_get("@#{action_name}_of_#{controller_path.tr("/", "_")}")
end
