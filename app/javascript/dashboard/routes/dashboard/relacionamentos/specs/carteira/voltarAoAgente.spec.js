import { mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import { guardarVolta } from 'dashboard/routes/dashboard/autonomia/agentes/utils/voltaAoAgente';
import ProntoDeSeguros from '../../components/carteira/trazer/ProntoDeSeguros.vue';
import ProntoDoAgger from '../../components/carteira/trazer/agger/ProntoDoAgger.vue';

// #4066 — quem veio do agente para trazer os seguros volta a ele pelo botão principal, na planilha, nos PDFs e no Agger.
withFullI18n('pt_BR');
const push = vi.hoisted(() => vi.fn());
vi.mock('vue-router', () => ({
  useRouter: () => ({ push }),
  useRoute: () => ({ params: { accountId: '1' } }),
}));

const chegaram = { seguros: 3, pessoas: 2, pessoasNovas: 0 };
const pronto = numeros =>
  mount(ProntoDeSeguros, { props: { chegaram: { ...chegaram, ...numeros } } });
const doAgger = andamento => mount(ProntoDoAgger, { props: { andamento } });
const daVolta = tela => tela.find('[data-voltar-ao-agente]');

describe('voltar ao agente depois de trazer os seguros', () => {
  beforeEach(() => {
    window.sessionStorage.clear();
    push.mockReset();
  });

  it('sem ter vindo de um agente, os botões de sempre', () => {
    const tela = pronto();
    expect(daVolta(tela).exists()).toBe(false);
    expect(tela.find('[data-carteira="trazer-outra"]').exists()).toBe(true);
    const agger = doAgger(chegaram);
    expect(daVolta(agger).exists()).toBe(false);
    expect(agger.find('[data-carteira="voltar-ao-inicio"]').exists()).toBe(
      true
    );
  });

  it('volta à opção na página do agente', async () => {
    guardarVolta({ conta: 1, passo: 'seguros', id: 7, nome: 'Clara' });
    const telas = [pronto(), doAgger(chegaram)];
    await Promise.all(
      telas.map(async tela => {
        expect(tela.findAll('button').map(botao => botao.text())).toEqual([
          'Voltar para Clara',
          'Ver os seguros',
        ]);
        await daVolta(tela).trigger('click');
      })
    );
    expect(push).toHaveBeenCalledTimes(2);
    expect(push).toHaveBeenLastCalledWith({
      name: 'autonomia_agent_panel',
      params: { accountId: '1', agentId: 7 },
      query: { opcao: 'seguro' },
    });
  });

  it('nenhum seguro entrou: não oferece a volta', () => {
    guardarVolta({ conta: 1, passo: 'seguros', id: 7, nome: 'Clara' });
    expect(daVolta(pronto({ seguros: 0 })).exists()).toBe(false);
    expect(daVolta(doAgger({ seguros: 0, naoEntraram: 2 })).exists()).toBe(
      false
    );
  });
});
