import { flushPromises, mount } from '@vue/test-utils';
import { ref } from 'vue';
import PessoasDoGrupoAPI from 'dashboard/api/pessoasDoGrupo';
import { clearLocalStorageOnLogout } from 'dashboard/store/utils/api';
import { useMarcarNoGrupo } from '../useMarcarNoGrupo';

const CAIXAS = {
  1: { channel_type: 'Channel::Api', waha_provider: true },
  2: { channel_type: 'Channel::Api' },
  3: { channel_type: 'Channel::Whatsapp' },
};
const conversa = ref({});
const flag = ref(true);
const GETTERS = {
  getCurrentAccountId: ref(7),
  getSelectedChat: conversa,
  'inboxes/getInbox': ref(id => CAIXAS[id]),
  'accounts/isFeatureEnabledonAccount': ref(
    (conta, nome) =>
      conta === 7 && nome === 'whatsapp_rich_native' && flag.value
  ),
};
vi.mock('dashboard/composables/store', () => ({
  useMapGetter: nome => GETTERS[nome],
}));

const ANA = { id: '1@lid', rotulo: '@Ana' };
const resposta = {
  data: {
    payload: [{ id: '1@lid', name: 'Ana', phone_number: '+5511900000001' }],
    complete: true,
  },
};

describe('useMarcarNoGrupo', () => {
  let id = 0;
  let grupo;
  const usar = () => {
    mount({
      setup() {
        grupo = useMarcarNoGrupo();
        return () => null;
      },
    });
    return grupo;
  };
  const emGrupo = (outra = {}) => {
    id += 1;
    conversa.value = { id, inbox_id: 1, whatsapp_api_group: true, ...outra };
  };

  beforeEach(() => {
    localStorage.clear();
    flag.value = true;
    emGrupo();
    vi.spyOn(PessoasDoGrupoAPI, 'daConversa').mockResolvedValue(resposta);
    usar();
  });
  afterEach(() => vi.useRealTimers());

  it('só liga em grupo, em caixa WAHA comum e com a flag da conta', () => {
    expect(grupo.value).not.toBeNull();

    [{ whatsapp_api_group: false }, { inbox_id: 2 }, { inbox_id: 3 }].forEach(
      outra => {
        emGrupo(outra);
        expect(grupo.value).toBeNull();
      }
    );
    emGrupo();
    flag.value = false;
    expect(grupo.value).toBeNull();
    conversa.value = undefined;
    expect(grupo.value).toBeNull();
  });

  it('carrega uma vez e renova depois de 5 minutos', async () => {
    vi.useFakeTimers({ toFake: ['Date'] });
    await grupo.value.carregar();
    await grupo.value.carregar();
    expect(grupo.value.pessoas).toHaveLength(1);
    expect(PessoasDoGrupoAPI.daConversa).toHaveBeenCalledTimes(1);
    expect(PessoasDoGrupoAPI.daConversa).toHaveBeenCalledWith(id);

    vi.setSystemTime(Date.now() + 5 * 60 * 1000);
    await grupo.value.carregar();
    expect(PessoasDoGrupoAPI.daConversa).toHaveBeenCalledTimes(2);
  });

  it('sem a agenda do celular faltam nomes: pergunta de novo depois de 1 minuto', async () => {
    vi.useFakeTimers({ toFake: ['Date'] });
    PessoasDoGrupoAPI.daConversa.mockResolvedValueOnce({
      data: { ...resposta.data, complete: false },
    });
    await grupo.value.carregar();
    await grupo.value.carregar();
    expect(PessoasDoGrupoAPI.daConversa).toHaveBeenCalledTimes(1);

    vi.setSystemTime(Date.now() + 60 * 1000);
    await grupo.value.carregar();
    expect(PessoasDoGrupoAPI.daConversa).toHaveBeenCalledTimes(2);
  });

  it('grupo sem ninguém para marcar: pergunta de novo depois de 1 minuto (#3743)', async () => {
    vi.useFakeTimers({ toFake: ['Date'] });
    PessoasDoGrupoAPI.daConversa.mockResolvedValueOnce({
      data: { payload: [], complete: true },
    });
    await grupo.value.carregar();
    await grupo.value.carregar();
    expect(PessoasDoGrupoAPI.daConversa).toHaveBeenCalledTimes(1);

    vi.setSystemTime(Date.now() + 60 * 1000);
    await grupo.value.carregar();
    expect(PessoasDoGrupoAPI.daConversa).toHaveBeenCalledTimes(2);
  });

  it('falhou: avisa, e o próximo @ tenta de novo', async () => {
    PessoasDoGrupoAPI.daConversa.mockRejectedValueOnce(new Error('503'));
    await grupo.value.carregar();
    expect(grupo.value).toMatchObject({ falhou: true, pessoas: null });
    expect(['oi @ana', 'oi', undefined].map(grupo.value.avisar)).toEqual([
      true,
      false,
      false,
    ]);

    await grupo.value.carregar();
    expect(grupo.value.falhou).toBe(false);
    expect(grupo.value.pessoas).toHaveLength(1);
  });

  it('a lista que chega depois da troca de conversa fica na conversa dela', async () => {
    let chegar;
    PessoasDoGrupoAPI.daConversa.mockReturnValueOnce(
      new Promise(resolver => {
        chegar = resolver;
      })
    );
    const primeira = conversa.value;
    grupo.value.carregar();
    emGrupo();
    chegar(resposta);
    await flushPromises();

    expect(grupo.value.pessoas).toBeNull();
    conversa.value = primeira;
    expect(grupo.value.pessoas).toHaveLength(1);
  });

  it('cada conversa tem as suas marcações, e enviar limpa só a dela', () => {
    const primeira = conversa.value;
    grupo.value.escolher(ANA);
    emGrupo();
    expect(grupo.value.marcacoes('@Ana oi')).toEqual([]);

    conversa.value = primeira;
    expect(grupo.value.marcacoes('@Ana oi')).toEqual([
      { id: '1@lid', text: '@Ana' },
    ]);
    grupo.value.limpar();
    expect(grupo.value.marcacoes('@Ana oi')).toEqual([]);
    expect(localStorage.getItem('marcacoesDoGrupo')).toBe('{}');
  });

  it('mesmo rótulo escolhido de novo: vale a última pessoa', () => {
    grupo.value.escolher(ANA);
    grupo.value.escolher({ id: '9@lid', rotulo: '@Ana' });

    expect(grupo.value.marcacoes('@Ana')).toEqual([
      { id: '9@lid', text: '@Ana' },
    ]);
  });

  it('o rascunho reaberto continua marcando, e sair da conta apaga', async () => {
    localStorage.setItem(
      'marcacoesDoGrupo',
      JSON.stringify({ '7-900': [ANA] })
    );
    conversa.value = { ...conversa.value, id: 900 };

    expect(grupo.value.marcacoes('@Ana oi')).toHaveLength(1);
    clearLocalStorageOnLogout();
    expect(localStorage.getItem('marcacoesDoGrupo')).toBeNull();
  });
});
