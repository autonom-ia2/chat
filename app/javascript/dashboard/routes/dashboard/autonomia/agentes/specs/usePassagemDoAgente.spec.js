import { ref } from 'vue';
import { flushPromises } from '@vue/test-utils';
import { usePassagemDoAgente } from '../composables/usePassagemDoAgente';

const api = vi.hoisted(() => ({
  ler: vi.fn(),
  escolher: vi.fn(),
  manter: vi.fn(),
}));
vi.mock('dashboard/api/autonomia/passagem', () => ({ default: api }));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/composables/store', async () => {
  const { computed } = await import('vue');
  return { useMapGetter: () => computed(() => 5) };
});
vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: (chave, valores) =>
      [chave.split('.').pop(), valores?.quem].filter(Boolean).join(':'),
  }),
}));

const ANA = { id: 4, name: 'Ana' };
const EU = { id: 5, name: 'Rita' };
const ler = async (dados, id = ref(7)) => {
  api.ler.mockResolvedValue({
    data: {
      passa: true,
      pode_escolher: true,
      quem: null,
      equipe: true,
      pessoas: [ANA, EU],
      tambem: [],
      ...dados,
    },
  });
  const passagem = usePassagemDoAgente(id, { nome: ref('Clara'), focar: 'x' });
  await passagem.carregar();
  return passagem;
};

describe('usePassagemDoAgente', () => {
  it('names who receives: the team, me or someone', async () => {
    expect((await ler({})).frase.value).toBe('FRASE_EQUIPE');
    expect((await ler({ quem: EU })).frase.value).toBe('FRASE_VOCE');
    const ana = await ler({ quem: ANA });
    expect(ana.frase.value).toBe('FRASE:Ana');
    expect(ana.quem.value).toBe('Ana');
    expect((await ler({ passa: false })).frase.value).toBe('');
  });

  it('offers the team first, then me, with the current one marked', async () => {
    const passagem = await ler({ quem: ANA });
    expect(passagem.opcoes.value.map(({ valor }) => valor)).toEqual([
      'equipe',
      5,
      4,
    ]);
    expect(passagem.inicial.value).toBe(4);
    expect((await ler({})).inicial.value).toBe('equipe');
  });

  it('with one person only, offers just that person, already marked', async () => {
    const passagem = await ler({ pessoas: [EU] });
    expect(passagem.opcoes.value.map(({ titulo }) => titulo)).toEqual(['VOCE']);
    expect(passagem.inicial.value).toBe(5);
  });

  it('does not offer the team when a channel has no one', async () => {
    const passagem = await ler({ passa: false, equipe: false });
    expect(passagem.opcoes.value.map(({ valor }) => valor)).toEqual([5, 4]);
  });

  it('keeps the AI agent that receives today marked, and saving it changes nothing', async () => {
    const passagem = await ler({ quem: { name: 'Léo' } });
    expect(passagem.opcoes.value[0]).toEqual({ valor: 'atual', titulo: 'Léo' });
    expect(passagem.inicial.value).toBe('atual');
    passagem.abrir();
    await passagem.salvar('atual');
    expect(api.escolher).not.toHaveBeenCalled();
    expect(passagem.aberta.value).toBe(false);
  });

  it('opens on who already receives when only part of the channels hands off', async () => {
    const passagem = await ler({
      passa: false,
      quem: ANA,
      sem_aviso: ['Site'],
    });
    expect(passagem.inicial.value).toBe(4);
    expect(passagem.semAviso.value).toEqual(['Site']);
  });

  it('completes the missing channels with the AI agent that already receives', async () => {
    const passagem = await ler({
      passa: false,
      quem: { name: 'Léo' },
      sem_aviso: ['Site'],
    });
    api.manter.mockResolvedValue({ data: { passa: true } });
    await passagem.salvar('atual');
    expect(api.manter).toHaveBeenCalledWith(7);
    expect(passagem.passa.value).toBe(true);
  });

  it('drops the reading of the previous agent as soon as the agent changes', async () => {
    const id = ref(7);
    const passagem = await ler({ quem: ANA }, id);
    id.value = 8;
    api.ler.mockReturnValue(new Promise(() => {}));
    passagem.carregar();
    expect(passagem.leitura.value).toBeNull();
  });

  it('ignores a save that ends after the agent changed', async () => {
    const id = ref(7);
    const passagem = await ler({ quem: ANA }, id);
    let responder;
    api.escolher.mockReturnValue(
      new Promise(resolve => {
        responder = resolve;
      })
    );
    const salvar = passagem.salvar(5);
    id.value = 8;
    await passagem.carregar();
    responder({ data: { passa: true, quem: EU } });
    await salvar;
    expect(passagem.quem.value).toBe('Ana');
    expect(passagem.salvando.value).toBe(false);
  });

  it('closes the drawer when a new reading fails', async () => {
    const passagem = await ler({ quem: ANA });
    passagem.abrir();
    api.ler.mockRejectedValue(new Error('500'));
    await passagem.carregar();
    expect(passagem.leitura.value).toBeNull();
    expect(passagem.aberta.value).toBe(false);
  });

  it('ignores the answer of another agent', async () => {
    const id = ref(7);
    let responder;
    api.ler.mockReturnValue(
      new Promise(resolve => {
        responder = resolve;
      })
    );
    const passagem = usePassagemDoAgente(id, {
      nome: ref('Clara'),
      focar: 'x',
    });
    passagem.carregar();
    id.value = 8;
    responder({ data: { passa: true } });
    await flushPromises();
    expect(passagem.leitura.value).toBeNull();
  });
});
