import { mount } from '@vue/test-utils';
import { ref } from 'vue';
import ContactsList from '../ContactsList.vue';

vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));
vi.mock('vue-router', () => ({ useRouter: () => ({}), useRoute: () => ({}) }));
vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({}),
  useMapGetter: () => ref({}),
}));

// #4084 — a página precisa saber que há um cartão em edição para não reler por
// baixo da pessoa.
it('avisa quando um cartão abre, fecha ou some da tela', async () => {
  const onEditing = vi.fn();
  const wrapper = mount(ContactsList, {
    props: { contacts: [{ id: 7, name: 'Ana' }], onEditing },
    global: {
      stubs: {
        ContactsCard: {
          emits: ['toggle'],
          template: '<button @click="$emit(\'toggle\')" />',
        },
      },
    },
  });
  await wrapper.get('button').trigger('click');
  await wrapper.get('button').trigger('click');
  await wrapper.get('button').trigger('click');
  wrapper.unmount();
  expect(onEditing.mock.calls).toEqual([[true], [false], [true], [false]]);
});
