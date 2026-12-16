import { mount } from '@vue/test-utils';
import EscolherPagina from '../EscolherPagina.vue';
import { criarLoja, destino, global } from './apoio';

// #3911 — a escolha da Página: uma livre já vem marcada, várias esperam a pessoa, a que já é canal leva a ele.

vi.mock('vue-i18n', async () => {
  const apoio = await import('./apoio');
  return { useI18n: () => ({ t: apoio.traduzir }) };
});

const pagina = (id, name, mais = {}) => ({
  id: String(id),
  name,
  jaCanal: false,
  canal: null,
  ...mais,
});
const CANAL = { name: 'settings_inbox_show', params: { inboxId: 71 } };
const montar = (paginas, props = {}, estado = {}) =>
  mount(EscolherPagina, {
    props: { paginas, ...props },
    global: global(criarLoja(estado)),
  });
const conectar = wrapper =>
  wrapper.find('[data-escolher-pagina]').trigger('submit');

describe('EscolherPagina', () => {
  it('várias livres: nenhuma marcada, e tocar sem escolher avisa', async () => {
    const wrapper = montar([pagina(1, 'Loja'), pagina(2, 'Filial')]);
    expect(wrapper.find('[role="radiogroup"]').exists()).toBe(true);
    expect(wrapper.findAll('input:checked')).toHaveLength(0);
    await conectar(wrapper);
    expect(wrapper.emitted('conectar')).toBeUndefined();
    expect(wrapper.find('[data-falta-escolher]').text()).toBe(
      'Marque a Página da empresa para continuar.'
    );
    await wrapper.find('input[value="2"]').setValue();
    expect(wrapper.find('[data-falta-escolher]').exists()).toBe(false);
    expect(wrapper.find('[data-conectar-a-pagina]').text()).toBe(
      'Conectar Filial'
    );
    await conectar(wrapper);
    expect(wrapper.emitted('conectar')[0][0].id).toBe('2');
  });

  it('uma livre entre as que já são canal: vem marcada, e as outras levam ao canal', async () => {
    const wrapper = montar([
      pagina(1, 'Loja', { jaCanal: true, canal: CANAL }),
      pagina(2, 'Filial'),
    ]);
    expect(wrapper.find('input').element.checked).toBe(true);
    expect(destino(wrapper.find('[data-abrir-o-canal]'))).toEqual(CANAL);
    await conectar(wrapper);
    expect(wrapper.emitted('conectar')[0][0].id).toBe('2');
  });

  it('a que já é canal sem a pessoa poder vê-lo: diz, e quem abre, sem um link que não abre', () => {
    const paginas = [pagina(1, 'Loja', { jaCanal: true }), pagina(2, 'Filial')];
    const wrapper = montar(paginas, {}, { papel: 'agent' });
    expect(wrapper.find('[data-ja-canal]').text()).toContain(
      'Já atende por aqui'
    );
    expect(wrapper.find('[data-quem-abre]').text()).toBe(
      'Quem administra a conta pode abrir.'
    );
    expect(wrapper.find('[data-abrir-o-canal]').exists()).toBe(false);
    // Para quem administra, a lista de canais só ainda não veio.
    expect(montar(paginas).find('[data-quem-abre]').exists()).toBe(false);
  });

  it('todas já são canal: sem botão de conectar, com o caminho para outra', async () => {
    const wrapper = montar([
      pagina(1, 'Loja', { jaCanal: true, canal: CANAL }),
      pagina(2, 'Filial', { jaCanal: true, canal: CANAL }),
    ]);
    expect(wrapper.find('[data-todas]').text()).toContain(
      'Suas Páginas já atendem por aqui'
    );
    expect(wrapper.find('[data-conectar-a-pagina]').exists()).toBe(false);
    // A única saída já vem à vista.
    await wrapper.find('[data-entrar-de-novo]').trigger('click');
    expect(wrapper.emitted('entrarDeNovo')).toHaveLength(1);
  });

  it('até 8 não tem busca; com 9, acha sem acento, e Enter na busca não conecta', async () => {
    const muitas = Array.from({ length: 8 }, (_, i) => pagina(i, `Loja ${i}`));
    expect(montar(muitas).find('[data-procurar]').exists()).toBe(false);
    const wrapper = montar([...muitas, pagina(9, 'Café São João')]);
    const campo = wrapper.find('[data-procurar]');
    await campo.setValue('cafe sao');
    const enter = new KeyboardEvent('keydown', {
      key: 'Enter',
      cancelable: true,
    });
    campo.element.dispatchEvent(enter);
    expect(enter.defaultPrevented).toBe(true);
    expect(wrapper.findAll('[data-pagina]')).toHaveLength(1);
    expect(wrapper.find('[data-pagina]').text()).toBe('Café São João');
    await campo.setValue('padaria');
    expect(wrapper.find('[data-nao-achou-na-busca]').exists()).toBe(true);
    expect(wrapper.findAll('[data-pagina]')).toHaveLength(0);
    await wrapper.find('[data-limpar-a-busca]').trigger('click');
    expect(wrapper.findAll('[data-pagina]')).toHaveLength(9);
    expect(wrapper.find('[data-limpar-a-busca]').exists()).toBe(false);
  });

  it('a marcada continua à vista quando a busca não a acha: nada conecta escondido', async () => {
    const muitas = Array.from({ length: 9 }, (_, i) => pagina(i, `Loja ${i}`));
    const wrapper = montar(muitas);
    await wrapper.find('input[value="3"]').setValue();
    await wrapper.find('[data-procurar]').setValue('loja 5');
    expect(wrapper.findAll('[data-pagina]').map(linha => linha.text())).toEqual(
      ['Loja 3', 'Loja 5']
    );
    await wrapper.find('[data-procurar]').setValue('padaria');
    expect(wrapper.findAll('[data-pagina]')).toHaveLength(1);
    expect(wrapper.find('[data-nao-achou-na-busca]').exists()).toBe(true);
  });
});
