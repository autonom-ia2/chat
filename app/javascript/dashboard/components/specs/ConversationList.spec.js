import { mount } from '@vue/test-utils';
import ConversationList from '../ConversationList.vue';

vi.mock('dashboard/composables/chatlist/useChatListKeyboardEvents', () => ({
  useChatListKeyboardEvents: () => {},
}));

// #3363 — o virtua usa a chave do item; sem ela, usa a posição, e o card de uma conversa passa a ser o de outra.
vi.mock('virtua/vue', async () => {
  const { h } = await vi.importActual('vue');
  return {
    Virtualizer: {
      props: ['data', 'itemProps'],
      render() {
        return this.data.map((item, index) => {
          const filhos = this.$slots.default({ item, index });
          const chave = filhos.length === 1 ? filhos[0].key : null;
          const doItem = this.itemProps?.({ item, index });
          return h('div', { ...doItem, key: chave ?? `_${index}` }, filhos);
        });
      },
    },
  };
});
const ConversationItem = {
  props: ['source'],
  template: '<button :data-id="source.id" />',
};

describe('ConversationList (#3363)', () => {
  it('quando a lista muda de ordem, o card continua sendo o da mesma conversa', async () => {
    const wrapper = mount(ConversationList, {
      props: { conversationList: [{ id: 1 }, { id: 2 }, { id: 3 }] },
      global: {
        stubs: {
          ConversationItem,
          IntersectionObserver: true,
        },
      },
    });
    const card = wrapper.find('[data-id="3"]').element;

    await wrapper.setProps({
      conversationList: [{ id: 3 }, { id: 1 }, { id: 2 }],
    });

    expect(wrapper.find('[data-id="3"]').element).toBe(card);
    expect(wrapper.find('button').element).toBe(card);
  });

  it('o "é aqui" do Guia acende só a primeira conversa (#4087)', () => {
    const wrapper = mount(ConversationList, {
      props: { conversationList: [{ id: 1 }, { id: 2 }], guia: 'lista' },
      global: { stubs: { ConversationItem, IntersectionObserver: true } },
    });

    const acesas = wrapper.findAll('[data-guia="lista"]');
    expect(acesas).toHaveLength(1);
    expect(acesas[0].find('[data-id="1"]').exists()).toBe(true);
  });
});
