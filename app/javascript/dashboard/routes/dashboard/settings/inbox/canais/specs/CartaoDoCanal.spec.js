import { mount } from '@vue/test-utils';
import CartaoDoCanal from '../CartaoDoCanal.vue';

// #3614 — nome longo não empurra o "⋯" e a seta para fora do cartão: a coluna do cartão é minmax(0, 1fr) e o nome
// encurta com reticências, com o nome inteiro no title.
vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: chave => chave, locale: { value: 'pt_BR' } }),
}));
vi.mock('vue-router', () => ({ useRouter: () => ({ push: vi.fn() }) }));

const NOME =
  'Atendimento Comercial da Corretora Central de Seguros e Benefícios do Brasil';

it('encurta o nome longo e guarda o nome inteiro no title', () => {
  const wrapper = mount(CartaoDoCanal, {
    props: {
      caixa: {
        id: 9,
        name: NOME,
        channel_type: 'Channel::Whatsapp',
        phone_number: '+5511900000001',
      },
      estado: 'funcionando',
      podeApagar: true,
      agora: 2_000_000,
    },
    global: {
      mocks: { $t: chave => chave },
      stubs: { RouterLink: { template: '<a><slot /></a>' } },
    },
  });

  expect(wrapper.get('li').classes()).toContain('grid-cols-1');
  const nome = wrapper.get('[data-nome]');
  expect(nome.classes()).toContain('truncate');
  expect(nome.attributes('title')).toBe(NOME);
  expect(wrapper.find('[data-mais-opcoes]').exists()).toBe(true);
  // A seta ">" fica na linha do selo, no rodapé do cartão.
  const rodape = wrapper.get('[data-selo]').element.parentElement;
  expect(rodape.querySelector('.i-lucide-chevron-right')).not.toBeNull();
});
