class Public::Api::V1::CsatSurveyController < PublicController
  before_action :set_conversation
  before_action :set_message

  def show; end

  def update
    if @message.csat_survey_expired?
      # Fork (#3617): a página é do cliente; o aviso sai no idioma da conta, não no padrão do servidor.
      error = I18n.with_locale(@message.account.locale) do
        I18n.t('errors.csat_survey.expired', count: @message.inbox.csat_response_window_days)
      end
      render json: { error: error }, status: :unprocessable_entity and return
    end

    @message.update!(message_update_params[:message])
  end

  private

  def set_conversation
    return if params[:id].blank?

    @conversation = Conversation.find_by!(uuid: params[:id])
  end

  def set_message
    @message = @conversation.messages.find_by!(content_type: 'input_csat')
  end

  def message_update_params
    params.permit(message: [{ submitted_values: [:name, :title, :value, { csat_survey_response: [:feedback_message, :rating] }] }])
  end
end
