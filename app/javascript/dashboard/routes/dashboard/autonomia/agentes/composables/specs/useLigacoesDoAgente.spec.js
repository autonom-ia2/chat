import {
  REGRA_PADRAO,
  estadoDasLigacoes,
  fraseDaRegra,
  paradaDaAgente,
  regraParaEditar,
  toquesValidos,
  useCaminhosDasLigacoes,
} from '../useLigacoesDoAgente';

const push = vi.fn();
vi.mock('vue-router', () => ({
  useRouter: () => ({ push }),
  useRoute: () => ({ fullPath: '/app/accounts/1/agents/7' }),
}));

const canal = { id: 1, nome: 'Vendas Centro', recebe_ligacao: true };

describe('useLigacoesDoAgente', () => {
  it('não mostra a linha sem a flag (o servidor não manda ligacoes)', () => {
    expect(estadoDasLigacoes(null)).toBeNull();
  });

  it('pede o canal antes de tudo, depois a ligação no canal, depois ativar', () => {
    expect(estadoDasLigacoes({ canal: null })).toBe('sem_canal');
    expect(
      estadoDasLigacoes({ canal: { ...canal, recebe_ligacao: false } })
    ).toBe('canal_sem_ligacao');
    expect(estadoDasLigacoes({ canal, regra: null })).toBe('desligado');
  });

  it('com o agente desligado no topo da página, não diz que ele atende (nem pede a chave antes)', () => {
    const regra = { ...REGRA_PADRAO };
    expect(
      estadoDasLigacoes({ canal, regra, chave_propria: false, atende: false })
    ).toBe('agente_desligado');
    expect(
      estadoDasLigacoes({ canal, regra, chave_propria: true, atende: true })
    ).toBe('ligado');
  });

  it('diz que falta a chave só com o atender ligado', () => {
    const regra = { ...REGRA_PADRAO };
    expect(estadoDasLigacoes({ canal, regra, chave_propria: false })).toBe(
      'sem_chave'
    );
    expect(
      estadoDasLigacoes({
        canal,
        regra: { ...regra, inbound: false },
        chave_propria: false,
      })
    ).toBe('nao_atende');
    expect(estadoDasLigacoes({ canal, regra, chave_propria: true })).toBe(
      'ligado'
    );
  });

  it('abre a gaveta com o padrão da primeira vez e completa a regra gravada', () => {
    expect(regraParaEditar({ regra: null })).toEqual({
      inbound: true,
      outbound: false,
      escreve_depois: false,
      greeting: '',
      answer: { business_hours: 'after_rings', outside: 'now', rings: 4 },
      sotaque: { modo: 'padrao' },
    });
    expect(
      regraParaEditar({ regra: { inbound: false, answer: { rings: 6 } } })
        .answer
    ).toEqual({ business_hours: 'after_rings', outside: 'now', rings: 6 });
  });

  // #3662: o sotaque gravado volta inteiro; a regra antiga, sem sotaque, abre no padrão.
  it('completa o sotaque da regra gravada', () => {
    expect(
      regraParaEditar({
        regra: { sotaque: { modo: 'escolher', escolhido: 'recife' } },
      }).sotaque
    ).toEqual({ modo: 'escolher', escolhido: 'recife' });
    expect(regraParaEditar({ regra: { inbound: true } }).sotaque).toEqual({
      modo: 'padrao',
    });
  });

  it('mantém os toques entre 2 e 8', () => {
    expect(toquesValidos(1)).toBe(2);
    expect(toquesValidos(9)).toBe(8);
    expect(toquesValidos(5)).toBe(5);
  });

  it('escreve a regra com o fora do horário só quando a caixa tem horário', () => {
    const t = (chave, valores) =>
      valores ? `${chave}:${valores.toques}` : chave;
    const regra = { ...REGRA_PADRAO };
    expect(fraseDaRegra(t, 'NS', { regra, canal: { com_horario: true } })).toBe(
      'NS.REGRA.AFTER_RINGS:4 NS.REGRA.FORA_NOW'
    );
    expect(
      fraseDaRegra(t, 'NS', { regra, canal: { com_horario: false } })
    ).toBe('NS.REGRA.SEM_HORARIO_AFTER_RINGS:4');
  });

  // #3759: na caixa da API oficial a agente atende no máximo aos 15 s; a linha não promete mais toques que isso.
  it('na caixa da API oficial, não passa do teto de toques', () => {
    const t = (chave, valores) =>
      valores ? `${chave}:${valores.toques}` : chave;
    const regra = {
      ...REGRA_PADRAO,
      answer: { ...REGRA_PADRAO.answer, rings: 6 },
    };
    expect(
      fraseDaRegra(t, 'NS', {
        regra,
        canal: { com_horario: false, teto_de_toques: 3 },
      })
    ).toBe('NS.REGRA.SEM_HORARIO_AFTER_RINGS:3');
    expect(toquesValidos(6, 3)).toBe(3);
  });

  it('não diz que atende quando a regra nunca atende', () => {
    const nunca = {
      ...REGRA_PADRAO,
      answer: { business_hours: 'never', outside: 'never', rings: 4 },
    };
    const comHorario = { ...canal, com_horario: true };
    expect(
      estadoDasLigacoes({
        canal: comHorario,
        regra: nunca,
        chave_propria: false,
      })
    ).toBe('nao_atende');
    expect(
      estadoDasLigacoes({
        canal: comHorario,
        regra: { ...nunca, answer: { ...nunca.answer, outside: 'now' } },
        chave_propria: true,
      })
    ).toBe('ligado');
    expect(
      estadoDasLigacoes({
        canal,
        regra: { ...nunca, answer: { ...nunca.answer, outside: 'now' } },
      })
    ).toBe('nao_atende');
  });

  it('#3530: a OpenAI recusou a chave: a linha e a página dizem que ela está parada', () => {
    const regra = { ...REGRA_PADRAO };
    const ligacoes = {
      canal,
      regra,
      chave_propria: true,
      parada: 'sem_credito',
    };

    expect(estadoDasLigacoes(ligacoes)).toBe('sem_credito');
    expect(paradaDaAgente(ligacoes)).toBe('sem_credito');
    expect(estadoDasLigacoes({ ...ligacoes, parada: 'chave_invalida' })).toBe(
      'chave_invalida'
    );
    // Sem chave nenhuma, o caminho é colocar a chave, não pôr crédito.
    expect(estadoDasLigacoes({ ...ligacoes, chave_propria: false })).toBe(
      'sem_chave'
    );
    expect(paradaDaAgente({ ...ligacoes, chave_propria: false })).toBeNull();
    expect(paradaDaAgente({ ...ligacoes, parada: null })).toBeNull();
  });

  it('#3642: a voz do contratado ainda em preparo: não diz que atende, e o que a pessoa resolve vem antes', () => {
    const regra = { ...REGRA_PADRAO };
    const ligacoes = { canal, regra, chave_propria: true, pronta: false };

    expect(estadoDasLigacoes(ligacoes)).toBe('preparando');
    expect(estadoDasLigacoes({ ...ligacoes, chave_propria: false })).toBe(
      'sem_chave'
    );
    expect(estadoDasLigacoes({ ...ligacoes, pronta: true })).toBe('ligado');
  });

  it('#3759: a porta oficial fora do ar: diz que toca para a equipe, só na caixa da API oficial', () => {
    const regra = { ...REGRA_PADRAO };
    const oficial = { ...canal, oficial: true };
    const ligacoes = {
      canal: oficial,
      regra,
      chave_propria: true,
      porta_fora: true,
    };

    expect(estadoDasLigacoes(ligacoes)).toBe('porta_fora');
    expect(estadoDasLigacoes({ ...ligacoes, porta_fora: false })).toBe(
      'ligado'
    );
    expect(estadoDasLigacoes({ ...ligacoes, canal })).toBe('ligado');
    // O que a pessoa resolve vem antes.
    expect(estadoDasLigacoes({ ...ligacoes, chave_propria: false })).toBe(
      'sem_chave'
    );
  });
});

describe('useCaminhosDasLigacoes · resolverAChave (#3530, o mesmo caminho da gravação #3508)', () => {
  beforeEach(() => push.mockClear());

  it('sem crédito abre a cobrança da OpenAI numa aba nova, sem passar pela página da chave', () => {
    const abrir = vi.spyOn(window, 'open').mockImplementation(() => null);
    useCaminhosDasLigacoes().resolverAChave('sem_credito');
    expect(abrir).toHaveBeenCalledWith(
      expect.stringContaining(
        'platform.openai.com/settings/organization/billing'
      ),
      '_blank',
      'noopener,noreferrer'
    );
    expect(push).not.toHaveBeenCalled();
    abrir.mockRestore();
  });

  it('chave recusada vai à página da chave com o motivo e a volta para a página do agente', () => {
    useCaminhosDasLigacoes().resolverAChave('chave_invalida');
    expect(push).toHaveBeenCalledWith({
      name: 'settings_applications_integration',
      params: { integration_id: 'crm_kanban_ai' },
      query: { voltar: '/app/accounts/1/agents/7', motivo: 'chave_invalida' },
    });
  });
});
