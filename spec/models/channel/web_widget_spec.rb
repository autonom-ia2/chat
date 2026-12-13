# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Channel::WebWidget do
  context 'when
  web widget channel' do
    let!(:channel_widget) { create(:channel_widget) }

    it 'pre chat options' do
      expect(channel_widget.pre_chat_form_options['pre_chat_message']).to eq 'Share your queries or comments here.'
      expect(channel_widget.pre_chat_form_options['pre_chat_fields'].length).to eq 3
    end
  end

  # #3753: o botão do chat no site fica no canal, com os mesmos valores que o SDK entende.
  describe 'chat button on the site' do
    let(:channel_widget) { create(:channel_widget) }

    it 'starts with the SDK defaults' do
      expect(channel_widget).to have_attributes(bubble_position: 'right', bubble_type: 'standard', launcher_title: '')
    end

    it 'keeps a valid choice, with the text trimmed' do
      channel_widget.update!(bubble_position: 'left', bubble_type: 'expanded_bubble', launcher_title: '  Fale conosco ')
      expect(channel_widget.reload).to have_attributes(bubble_position: 'left', bubble_type: 'expanded_bubble',
                                                       launcher_title: 'Fale conosco')
      channel_widget.update!(launcher_title: nil)
      expect(channel_widget.reload.launcher_title).to eq('')
    end

    it 'refuses what the SDK does not understand' do
      channel_widget.assign_attributes(bubble_position: 'top', bubble_type: 'square', launcher_title: 'a' * 41)
      expect(channel_widget).not_to be_valid
      expect(channel_widget.errors.attribute_names).to include(:bubble_position, :bubble_type, :launcher_title)
    end
  end
end
