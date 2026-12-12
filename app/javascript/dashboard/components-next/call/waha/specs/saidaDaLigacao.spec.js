import { ESTADOS } from '../estados';
import {
  ACOES_DE_SAIDA,
  avisoDaSaida,
  outraEmCurso,
  rotaParaReconectar,
  seloDaSaida,
  textoDeChamando,
} from '../saidaDaLigacao';

// A chave e os valores, para conferir qual texto o cartão pediu.
const tx = (chave, valores) =>
  valores ? `${chave} ${JSON.stringify(valores)}` : chave;

describe('o cartão da ligação feita pelo atendente (#3509)', () => {
  it('o selo: preparando, chamando (pulsando), não ligou, sem resposta e recusou', () => {
    expect(seloDaSaida(ESTADOS.ABRINDO_MICROFONE, tx)).toMatchObject({
      texto: 'PREPARANDO',
    });
    expect(seloDaSaida(ESTADOS.CHAMANDO, tx)).toMatchObject({
      texto: 'CHAMANDO',
      pulsa: true,
    });
    expect(seloDaSaida(ESTADOS.TOCANDO_NO_CLIENTE, tx).texto).toBe('CHAMANDO');
    expect(seloDaSaida(ESTADOS.LIMITE, tx).texto).toBe('NAO_LIGOU_SELO');
    expect(seloDaSaida(ESTADOS.MICROFONE_BLOQUEADO, tx).texto).toBe(
      'NAO_LIGOU_SELO'
    );
    expect(seloDaSaida(ESTADOS.OCUPADO, tx).texto).toBe('SEM_RESPOSTA_SELO');
    expect(seloDaSaida(ESTADOS.RECUSADA, tx).texto).toBe('RECUSOU_SELO');
  });

  it('em ligação e encerrada usam o selo de quem recebe', () => {
    expect(seloDaSaida(ESTADOS.EM_LIGACAO, tx)).toBeNull();
    expect(seloDaSaida(ESTADOS.ENCERRADA, tx)).toBeNull();
  });

  it('chamando: o texto muda quando o celular do cliente confirma', () => {
    expect(textoDeChamando(ESTADOS.CHAMANDO, 'Carlos', tx)).toBe(
      'SAIDA.CHAMANDO_TEXTO {"nome":"Carlos"}'
    );
    expect(textoDeChamando(ESTADOS.TOCANDO_NO_CLIENTE, 'Carlos', tx)).toBe(
      'SAIDA.TOCANDO_TEXTO {"nome":"Carlos"}'
    );
    expect(textoDeChamando(ESTADOS.EM_LIGACAO, 'Carlos', tx)).toBe('');
  });

  it('não falou: o mesmo cartão para os quatro motivos, só o título muda, e diz que fica registrada', () => {
    const titulos = [
      ESTADOS.OCUPADO,
      ESTADOS.RECUSADA,
      ESTADOS.NAO_ATENDEU,
      ESTADOS.NAO_CHEGOU,
    ].map(estado => {
      const aviso = avisoDaSaida(estado, {}, 'Carlos', tx);
      expect(aviso).toMatchObject({
        tom: 'neutro',
        rodape: 'SAIDA.FICA_REGISTRADA',
      });
      return aviso.titulo;
    });

    expect(new Set(titulos).size).toBe(4);
    expect(titulos[0]).toBe('SAIDA.TITULO_OCUPADO {"nome":"Carlos"}');
  });

  it('chamando não tem caixa de aviso; em ligação usa a de quem recebe', () => {
    expect(avisoDaSaida(ESTADOS.CHAMANDO, {}, 'Carlos', tx)).toBeNull();
    expect(avisoDaSaida(ESTADOS.EM_LIGACAO, {}, 'Carlos', tx)).toBeUndefined();
  });

  it('caixa desconectada: quem reconecta lê como; os outros leem a quem pedir', () => {
    expect(
      avisoDaSaida(
        ESTADOS.CAIXA_DESCONECTADA,
        { podeReconectar: true },
        'Carlos',
        tx
      ).texto
    ).toBe('SAIDA.DESCONECTADA_ADMIN');
    expect(
      avisoDaSaida(
        ESTADOS.CAIXA_DESCONECTADA,
        { podeReconectar: false, quemReconecta: ['Ana', 'Bia', 'Caio'] },
        'Carlos',
        tx
      ).texto
    ).toBe('SAIDA.DESCONECTADA_ATENDENTE {"nomes":"Ana, Bia SAIDA.OU Caio"}');
    expect(
      avisoDaSaida(ESTADOS.CAIXA_DESCONECTADA, {}, 'Carlos', tx).texto
    ).toBe('SAIDA.DESCONECTADA_ATENDENTE {"nomes":"SAIDA.O_ADMINISTRADOR"}');
  });

  it('Híbrido desconectado (#3748): só a ligação parou, e o texto diz que a mensagem sai', () => {
    const admin = avisoDaSaida(
      ESTADOS.CAIXA_DESCONECTADA,
      { podeReconectar: true, hibrido: true, mensagemSai: true },
      'Carlos',
      tx
    );
    expect(admin.titulo).toBe('SAIDA.HIBRIDO_DESCONECTADO_TITULO');
    expect(admin.texto).toBe('SAIDA.HIBRIDO_DESCONECTADO_ADMIN');
    expect(
      avisoDaSaida(
        ESTADOS.CAIXA_DESCONECTADA,
        {
          podeReconectar: false,
          quemReconecta: ['Ana'],
          hibrido: true,
          mensagemSai: true,
        },
        'Carlos',
        tx
      ).texto
    ).toBe('SAIDA.HIBRIDO_DESCONECTADO_ATENDENTE {"nomes":"Ana"}');
    // Janela de 24 horas fechada: o texto não promete mensagem.
    expect(
      avisoDaSaida(
        ESTADOS.CAIXA_DESCONECTADA,
        { podeReconectar: true, hibrido: true, mensagemSai: false },
        'Carlos',
        tx
      ).texto
    ).toBe('SAIDA.HIBRIDO_DESCONECTADO_ADMIN_SEM_JANELA');
    // Fechada, com modelo na caixa: o modelo sai pela oficial, e o texto leva a ele.
    const comModelo = { hibrido: true, mensagemSai: false, temModelo: true };
    expect(
      avisoDaSaida(
        ESTADOS.CAIXA_DESCONECTADA,
        { ...comModelo, podeReconectar: true },
        'Carlos',
        tx
      ).texto
    ).toBe('SAIDA.HIBRIDO_DESCONECTADO_ADMIN_MODELO');
    expect(
      avisoDaSaida(
        ESTADOS.CAIXA_DESCONECTADA,
        { ...comModelo, podeReconectar: false, quemReconecta: ['Ana', 'Bia'] },
        'Carlos',
        tx
      ).texto
    ).toBe(
      'SAIDA.HIBRIDO_DESCONECTADO_ATENDENTE_MODELO {"nomes":"Ana SAIDA.OU Bia"}'
    );
  });

  it('sem WhatsApp na caixa com o Híbrido (#3748): a mensagem (ou o modelo) chega pela conversa', () => {
    const aberta = avisoDaSaida(
      ESTADOS.SEM_WHATSAPP,
      { hibrido: true, mensagemSai: true },
      'Carlos',
      tx
    );
    expect(aberta.titulo).toBe(
      'SAIDA.HIBRIDO_SEM_WHATSAPP_TITULO {"nome":"Carlos"}'
    );
    expect(aberta.texto).toBe(
      'SAIDA.HIBRIDO_SEM_WHATSAPP_TEXTO {"nome":"Carlos"}'
    );
    expect(
      avisoDaSaida(
        ESTADOS.SEM_WHATSAPP,
        { hibrido: true, mensagemSai: false, temModelo: true },
        'Carlos',
        tx
      ).texto
    ).toBe('SAIDA.HIBRIDO_SEM_WHATSAPP_MODELO {"nome":"Carlos"}');
    // Fechada e sem modelo: nada chega agora, e o cartão diz isso sem negar o WhatsApp do cliente.
    expect(
      avisoDaSaida(
        ESTADOS.SEM_WHATSAPP,
        { hibrido: true, mensagemSai: false, temModelo: false },
        'Carlos',
        tx
      ).texto
    ).toBe('SAIDA.HIBRIDO_SEM_WHATSAPP_SEM_JANELA {"nome":"Carlos"}');
  });

  it('sem WhatsApp: confere o número e anota no contato', () => {
    expect(avisoDaSaida(ESTADOS.SEM_WHATSAPP, {}, 'Carlos', tx).texto).toBe(
      'SAIDA.SEM_WHATSAPP_TEXTO {"nome":"Carlos"}'
    );
  });

  it('já em ligação: em curso abre aqui; chamando espera; sem saber qual, tenta de novo', () => {
    const emCurso = { status: 'in-progress', caller: { name: 'Ana' } };
    const chamando = { status: 'ringing', caller: { phone: '+5511' } };

    expect(outraEmCurso(emCurso)).toBe(true);
    expect(outraEmCurso(chamando)).toBe(false);
    expect(outraEmCurso(null)).toBe(false);
    expect(
      avisoDaSaida(ESTADOS.JA_EM_LIGACAO, { outra: emCurso }, 'Carlos', tx)
    ).toMatchObject({
      tom: 'ambar',
      titulo: 'SAIDA.JA_EM_LIGACAO_TITULO',
      texto: 'SAIDA.JA_EM_LIGACAO_TEXTO {"atual":"Ana"}',
    });
    expect(
      avisoDaSaida(ESTADOS.JA_EM_LIGACAO, { outra: chamando }, 'Carlos', tx)
        .texto
    ).toBe('SAIDA.JA_CHAMANDO_TEXTO {"atual":"+5511"}');
    expect(
      avisoDaSaida(ESTADOS.JA_EM_LIGACAO, { outra: null }, 'Carlos', tx).texto
    ).toBe('SAIDA.JA_EM_LIGACAO_SEM_NOME');
    expect(ACOES_DE_SAIDA).toContain(ESTADOS.JA_EM_LIGACAO);
  });

  it('não deu para ligar (motor, microfone): um título só, com o que fazer', () => {
    [
      ESTADOS.NAO_LIGOU,
      ESTADOS.SEM_MICROFONE,
      ESTADOS.MICROFONE_OCUPADO,
    ].forEach(estado => {
      expect(avisoDaSaida(estado, {}, 'Carlos', tx)).toMatchObject({
        tom: 'ambar',
        titulo: 'SAIDA.NAO_LIGOU_TITULO',
      });
    });
    expect(
      avisoDaSaida(ESTADOS.MICROFONE_BLOQUEADO, {}, 'Carlos', tx).passos
    ).toHaveLength(3);
  });

  it('microfone liberado: o aviso diz que prepara a ligação e que o celular ainda não toca (#3564)', () => {
    expect(
      avisoDaSaida(ESTADOS.ABRINDO_MICROFONE, {}, 'Carlos', tx).titulo
    ).toBe('SAIDA.PERMITIR_TITULO');
    expect(
      avisoDaSaida(
        ESTADOS.ABRINDO_MICROFONE,
        { microfonePronto: true },
        'Carlos',
        tx
      )
    ).toMatchObject({
      tom: 'azul',
      titulo: 'SAIDA.PREPARANDO_TITULO {"nome":"Carlos"}',
      texto: 'SAIDA.PREPARANDO_TEXTO {"nome":"Carlos"}',
    });
  });

  it('o cartão usa as ações da saída do microfone até a ligação que caiu, mas não em ligação', () => {
    expect(ACOES_DE_SAIDA).toEqual(
      expect.arrayContaining([
        ESTADOS.ABRINDO_MICROFONE,
        ESTADOS.CHAMANDO,
        ESTADOS.OCUPADO,
        ESTADOS.LIMITE,
        ESTADOS.CAIU,
      ])
    );
    expect(ACOES_DE_SAIDA).not.toContain(ESTADOS.EM_LIGACAO);
    expect(ACOES_DE_SAIDA).not.toContain(ESTADOS.ENCERRADA);
  });
});

describe('reconectar a caixa desconectada pelo cartão', () => {
  const params = { accountId: 1, inboxId: 7 };

  it('a caixa WAHA vai à aba de conexão; a oficial com o Híbrido, à página WhatsApp API (#3748)', () => {
    expect(rotaParaReconectar('gestor', params)).toEqual({
      name: 'settings_inbox_show',
      params: { ...params, tab: 'connection' },
    });
    expect(rotaParaReconectar('hibrido', params)).toEqual({
      name: 'settings_inbox_show',
      params: { ...params, tab: 'whatsapp-api' },
    });
  });

  it('quem recebeu a caixa por convite ou é membro vai à tela do convite', () => {
    expect(rotaParaReconectar('convite', params)).toEqual({
      name: 'autonomia_invite_connection',
      params,
    });
  });
});
