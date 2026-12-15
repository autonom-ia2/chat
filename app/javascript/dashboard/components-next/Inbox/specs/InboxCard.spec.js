import { shallowMount } from '@vue/test-utils';
import InboxCard from '../InboxCard.vue';

const UNREAD_DOT = 'p .bg-n-iris-10';
const SENDER_NAME = 'p .font-medium';

const mountCard = (inboxItem = {}) =>
  shallowMount(InboxCard, {
    props: {
      inboxItem: {
        id: 1,
        readAt: null,
        pushMessageBody: 'Jane Doe: Hello there',
        primaryActor: { meta: { sender: { name: 'Jane Doe' } } },
        ...inboxItem,
      },
      stateInbox: { name: 'Support', channelType: 'Channel::WebWidget' },
    },
  });

const messageText = wrapper => wrapper.get('p').text();

describe('InboxCard', () => {
  it('shows the sender name with emphasis followed by the message', () => {
    const wrapper = mountCard();

    expect(wrapper.get(SENDER_NAME).text()).toBe('Jane Doe:');
    expect(messageText(wrapper)).toBe('Jane Doe: Hello there');
  });

  it('shows the unread dot only for unread notifications', () => {
    expect(mountCard().find(UNREAD_DOT).exists()).toBe(true);
    expect(mountCard({ readAt: 1700000000 }).find(UNREAD_DOT).exists()).toBe(
      false
    );
  });

  it('drops the leading separator when there is no sender name', () => {
    const wrapper = mountCard({ pushMessageBody: ': Hello there' });

    expect(wrapper.find(SENDER_NAME).exists()).toBe(false);
    expect(messageText(wrapper)).toBe('Hello there');
  });

  it('shows the whole body as the message when there is no separator', () => {
    const wrapper = mountCard({ pushMessageBody: 'Hello there' });

    expect(wrapper.find(SENDER_NAME).exists()).toBe(false);
    expect(messageText(wrapper)).toBe('Hello there');
  });

  it('emphasises only the text before the first colon', () => {
    const wrapper = mountCard({ pushMessageBody: 'Jane Doe: Meet at 10:30' });

    expect(wrapper.get(SENDER_NAME).text()).toBe('Jane Doe:');
    expect(messageText(wrapper)).toBe('Jane Doe: Meet at 10:30');
  });

  it('shows markup in the sender name and message as text', () => {
    const name = 'Jane <img src="x">';
    const message = '<form><input name="field"></form><b>Hello</b>';
    const wrapper = mountCard({ pushMessageBody: `${name}: ${message}` });

    expect(wrapper.find('form').exists()).toBe(false);
    expect(wrapper.find('input').exists()).toBe(false);
    expect(wrapper.find('img').exists()).toBe(false);
    expect(wrapper.find('b').exists()).toBe(false);
    expect(wrapper.get(SENDER_NAME).text()).toBe(`${name}:`);
    expect(messageText(wrapper)).toBe(`${name}: ${message}`);
  });

  it('#3326: o aviso da conexão mostra o ícone da caixa no lugar da foto', () => {
    const card = mountCard({
      notificationType: 'whatsapp_conexao',
      pushMessageBody: 'Vendas: desconectado desde ontem',
      primaryActor: { id: 5, inboxId: 3 },
    });

    expect(card.findComponent({ name: 'Avatar' }).exists()).toBe(false);
    expect(mountCard().findComponent({ name: 'Avatar' }).exists()).toBe(true);
    expect(messageText(card)).toBe('Vendas: desconectado desde ontem');
  });

  it('#3508: o aviso da chave da OpenAI mostra o ícone da chave no lugar da foto', () => {
    const card = mountCard({
      notificationType: 'ia_da_conta',
      pushMessageBody: 'Acabou o crédito na OpenAI.',
      primaryActor: { id: 3, appId: 'crm_kanban_ai' },
    });

    expect(card.find('[data-aviso-da-ia-da-conta]').exists()).toBe(true);
    expect(card.findComponent({ name: 'Avatar' }).exists()).toBe(false);
  });

  it('#3719: o aviso do Agente de Cotação mostra o escudo da Cotação no lugar da foto', () => {
    const card = mountCard({
      notificationType: 'cotacao_plano',
      pushMessageBody: 'Hoje é o último dia grátis de Duda.',
      primaryActor: { id: 4 },
    });

    expect(card.find('[data-aviso-da-cotacao]').exists()).toBe(true);
    expect(card.find('[data-aviso-da-ia-da-conta]').exists()).toBe(false);
    expect(card.findComponent({ name: 'Avatar' }).exists()).toBe(false);
    expect(messageText(card)).toBe('Hoje é o último dia grátis de Duda.');
  });

  it('#3912: o aviso da Prospecção mostra a lupa da Prospecção no lugar da foto', () => {
    const card = mountCard({
      notificationType: 'prospeccao_plano',
      pushMessageBody:
        'As buscas novas da Prospecção estão em pausa: os dias grátis acabaram.',
      primaryActor: { id: 5 },
    });

    expect(card.find('[data-aviso-da-prospeccao]').exists()).toBe(true);
    expect(card.find('[data-aviso-da-cotacao]').exists()).toBe(false);
    expect(card.findComponent({ name: 'Avatar' }).exists()).toBe(false);
    // Aviso da conta não tem remetente: o trecho antes dos dois-pontos não vira nome em negrito.
    expect(card.find(SENDER_NAME).exists()).toBe(false);
    expect(messageText(card)).toBe(
      'As buscas novas da Prospecção estão em pausa: os dias grátis acabaram.'
    );
  });
});
