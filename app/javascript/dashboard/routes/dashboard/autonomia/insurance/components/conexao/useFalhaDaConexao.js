import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useCanManage } from 'dashboard/composables/useCanManage';
import { FAILURE_CAUSES } from '../../insuranceContract';
import { useConexaoDaCotacao } from './useConexaoDaCotacao';
import { quando } from './quando';
import {
  PRAZO_DA_SESSAO_MS,
  PRAZO_DO_SUPORTE_MS,
  TELAS_PARADAS,
  passouDoPrazo,
  venceEm,
} from './telaDaFalha';

// #3703 PR 3 e 5 — o que o topo e o corpo dizem em cada tela de `telaDaFalha`: a frase e o selo do topo, o destaque
// (o problema com o passo que resolve, ou o "a gente está resolvendo"), e a linha do estado em "Sua conexão".
// Toda tela tem um caminho: uma ação, o conserto automático com prazo, ou quem resolve (regra de ouro).
const NS = 'INSURANCE.CONEXAO_NOVA.FALHA';
const HORA_MS = 60 * 60 * 1000;

export const useFalhaDaConexao = () => {
  const { t } = useI18n();
  const canManage = useCanManage('insurance_manage');
  const {
    conexao,
    agente,
    situacaoDoAgente,
    telaPara,
    agora: relogio,
  } = useConexaoDaCotacao();

  const tela = computed(() => telaPara(canManage.value));
  const nome = computed(
    () => agente.value?.name?.trim() || t('INSURANCE.AGENTE_NOVO.SEM_NOME')
  );
  const cotando = computed(() => situacaoDoAgente.value === 'cotando');
  // A frase fala do agente só quando ele estava cotando; senão, da conexão (como no PR 2).
  const comAgente = (chave, chaveSem) =>
    cotando.value ? t(chave, { agente: nome.value }) : t(chaveSem);
  const parou = () =>
    comAgente(
      'INSURANCE.CONEXAO_NOVA.TOPO.PAROU',
      'INSURANCE.CONEXAO_NOVA.TOPO.PAROU_SEM_AGENTE'
    );

  const config = computed(() => {
    const c = conexao.value;
    const agora = relogio.value.getTime();
    const desde = quando(t, c.fora_desde);
    const tentativa = quando(t, c.last_healthcheck_at || c.updated_at);
    const nuncaLida = !c.last_capability_scan_at;
    const horas = c.fora_desde
      ? Math.max(
          1,
          Math.floor((agora - new Date(c.fora_desde).getTime()) / HORA_MS)
        )
      : 0;
    const prazo = ms => {
      const vence = venceEm(c.fora_desde, ms);
      return vence ? quando(t, new Date(vence).toISOString()) : '';
    };
    const SELO_PARADO = {
      texto: t('INSURANCE.CONEXAO_NOVA.SELO.PARADO'),
      tom: 'mal',
    };
    const SELO_ESPERANDO = { texto: t(`${NS}.SELO.ESPERANDO`), tom: 'esp' };
    const SELO_SUPORTE = { texto: t(`${NS}.SELO.SUPORTE`), tom: 'esp' };
    const estado = (
      titulo,
      texto,
      tom = 'ambar',
      icone = 'i-lucide-clock'
    ) => ({
      titulo: t(`${NS}.ESTADO.${titulo}`),
      texto: texto || t(`${NS}.ESTADO.SEM_HORA`),
      tom,
      icone,
    });

    switch (tela.value) {
      case 'vagas':
        return {
          frase: nuncaLida ? t(`${NS}.TOPO.FALTA_VAGA`) : parou(),
          selo: SELO_PARADO,
          destaque: {
            tom: 'ambar',
            icone: 'i-lucide-users-round',
            titulo: t(`${NS}.VAGAS.TITULO`),
            texto: canManage.value
              ? t(`${NS}.VAGAS.TEXTO`)
              : t(`${NS}.VAGAS.SO_VE`),
            acao: canManage.value ? 'tentar' : 'recado',
            recado: t(`${NS}.VAGAS.RECADO`),
            rodape: t(`${NS}.VAGAS.SOZINHO`),
          },
          estado: estado(
            'SEM_VAGA',
            tentativa && t(`${NS}.ESTADO.TENTATIVA`, { quando: tentativa })
          ),
        };
      case 'primeira_fora': {
        const demorou = passouDoPrazo(c.fora_desde, PRAZO_DO_SUPORTE_MS, agora);
        return {
          frase: comAgente(
            `${NS}.TOPO.ESPERANDO_AGENTE`,
            `${NS}.TOPO.ESPERANDO`
          ),
          // A primeira conexão ainda está a caminho: "Conectando", e não o "Esperando o Aggilizador" que a linha repete.
          selo: {
            texto: t('INSURANCE.CONEXAO_NOVA.SELO.CONECTANDO'),
            tom: 'esp',
          },
          destaque: {
            tom: 'ambar',
            icone: 'i-lucide-hourglass',
            // Depois do prazo, o título diz desde quando: "não respondeu agora" contradizia o "já faz 3 horas".
            titulo:
              demorou && desde
                ? t(`${NS}.DEMORANDO.TITULO`, { quando: desde })
                : t(`${NS}.PRIMEIRA_FORA.TITULO`),
            texto: demorou
              ? t(`${NS}.PRIMEIRA_FORA.DEMORANDO`, { n: horas }, horas)
              : t(`${NS}.PRIMEIRA_FORA.TEXTO`),
            acao: demorou ? 'ajuda' : null,
            ajuda: { motivo: 'PRIMEIRA_FORA', variante: 'principal' },
            // A hora já está em "Sua conexão": o rodapé só diz o que acontece se a senha estiver errada.
            rodape: t(`${NS}.PRIMEIRA_FORA.RODAPE`),
          },
          // A linha diz a última tentativa, não "não respondeu": com o título "não responde desde 21h12", a hora da
          // tentativa (00h08) parecia outro fato.
          estado: estado(
            'ESPERANDO',
            tentativa && t(`${NS}.ESTADO.TENTOU`, { quando: tentativa })
          ),
        };
      }
      case 'agger_fora':
        return {
          frase: comAgente(`${NS}.TOPO.VOLTA`, `${NS}.TOPO.VOLTA_SEM_AGENTE`),
          selo: SELO_ESPERANDO,
          destaque: {
            tom: 'ambar',
            icone: 'i-lucide-hourglass',
            titulo: t(`${NS}.AGGER_FORA.TITULO`),
            texto: t(`${NS}.AGGER_FORA.TEXTO`),
          },
          estado: estado(
            'ESPERANDO',
            tentativa && t(`${NS}.ESTADO.NAO_RESPONDEU`, { quando: tentativa })
          ),
        };
      case 'demorando':
        return {
          frase: comAgente(`${NS}.TOPO.VOLTA`, `${NS}.TOPO.VOLTA_SEM_AGENTE`),
          selo: SELO_ESPERANDO,
          destaque: {
            tom: 'ambar',
            icone: 'i-lucide-hourglass',
            titulo: t(`${NS}.DEMORANDO.TITULO`, { quando: desde }),
            texto: t(`${NS}.DEMORANDO.TEXTO`, { n: horas }, horas),
            acao: 'ajuda',
            ajuda: { motivo: 'AGGER_FORA', variante: 'principal' },
            rodape: t(`${NS}.DEMORANDO.RODAPE`),
          },
          estado: estado(
            'ESPERANDO',
            t(`${NS}.ESTADO.DESDE`, { quando: desde })
          ),
        };
      case 'sessao_caiu': {
        const ate = prazo(PRAZO_DA_SESSAO_MS);
        return {
          frase: comAgente(
            `${NS}.TOPO.VOLTA_CONEXAO`,
            `${NS}.TOPO.VOLTA_CONEXAO_SEM_AGENTE`
          ),
          selo: { texto: t(`${NS}.SELO.ENTRANDO`), tom: 'esp' },
          destaque: {
            tom: 'ambar',
            icone: 'i-lucide-refresh-cw',
            titulo: t(`${NS}.SESSAO.TITULO`),
            texto: [
              t(`${NS}.SESSAO.TEXTO`),
              ate
                ? t(`${NS}.SESSAO.PRAZO`, { prazo: ate })
                : t(`${NS}.SESSAO.PRAZO_SEM_DATA`),
            ].join(' '),
            acao: 'ajuda',
            ajuda: { motivo: 'SESSAO', variante: 'link' },
            rodape: desde && t(`${NS}.SESSAO.RODAPE`, { quando: desde }),
          },
          estado: estado(
            'ENTRANDO',
            desde && t(`${NS}.ESTADO.CAIU`, { quando: desde })
          ),
        };
      }
      case 'sessao_caiu_passou':
        return {
          frase: parou(),
          selo: SELO_SUPORTE,
          destaque: {
            tom: 'ambar',
            icone: 'i-lucide-life-buoy',
            titulo: t(`${NS}.SESSAO_PASSOU.TITULO`),
            texto: t(`${NS}.SESSAO_PASSOU.TEXTO`),
            acao: 'ajuda',
            ajuda: { motivo: 'SESSAO', variante: 'principal' },
          },
          estado: estado(
            'SUPORTE',
            desde && t(`${NS}.ESTADO.CAIU`, { quando: desde })
          ),
        };
      case 'conserto_nosso': {
        // #3755: a equipe recebe o aviso sozinha quando a causa é nossa. Até ele estar no ar, o campo não vem: `false`.
        // #3955: o Aggilizador não deixa a plataforma entrar. Já está com a gente, com aviso automático ou não. Quem
        // nunca conectou não "parou", e a senha dele ninguém conferiu ainda: o texto não afirma nada sobre ela.
        const recusa = c.failure?.cause === FAILURE_CAUSES.ACCESS_BLOCKED;
        const primeira = recusa && nuncaLida;
        const avisada = c.equipe_avisada === true || recusa;
        let texto = 'AVISADA_TEXTO';
        if (recusa) texto = primeira ? 'RECUSA_TEXTO_PRIMEIRA' : 'RECUSA_TEXTO';
        if (avisada) {
          return {
            frase: primeira ? t(`${NS}.TOPO.SO_VE_PRIMEIRA`) : parou(),
            selo: { texto: t(`${NS}.SELO.COM_O_SUPORTE`), tom: 'esp' },
            destaque: {
              tom: 'azul',
              icone: 'i-lucide-wrench',
              titulo: t(
                `${NS}.SUPORTE.${recusa ? 'RECUSA_TITULO' : 'AVISADA_TITULO'}`
              ),
              texto: t(`${NS}.SUPORTE.${texto}`),
              acao: 'ajuda',
              ajuda: {
                motivo: 'SUPORTE',
                variante: 'link',
                rotulo: t(`${NS}.SUPORTE.FALAR`),
              },
              rodape:
                desde && t(`${NS}.SUPORTE.AVISADA_RODAPE`, { quando: desde }),
            },
            estado: estado(
              'COM_O_SUPORTE',
              desde && t(`${NS}.ESTADO.DESDE_QUANDO`, { quando: desde })
            ),
          };
        }
        return {
          frase: parou(),
          selo: SELO_SUPORTE,
          destaque: {
            tom: 'ambar',
            icone: 'i-lucide-life-buoy',
            titulo: t(`${NS}.SUPORTE.TITULO`),
            texto: t(`${NS}.SUPORTE.TEXTO`),
            acao: 'ajuda',
            ajuda: { motivo: 'SUPORTE', variante: 'principal' },
            rodapeDaAjuda: true,
          },
          estado: estado(
            'SUPORTE',
            desde && t(`${NS}.ESTADO.DESDE_QUANDO`, { quando: desde })
          ),
        };
      }
      case 'recusado_sem_motivo':
        return {
          frase: parou(),
          selo: SELO_PARADO,
          destaque: {
            tom: 'rubi',
            icone: 'i-lucide-key-round',
            titulo: t(`${NS}.RECUSADO.TITULO`),
            texto: canManage.value
              ? t(`${NS}.RECUSADO.TEXTO`)
              : t(`${NS}.RECUSADO.SO_VE`),
            acao: canManage.value ? 'senha' : 'recado',
            ajuda: { motivo: 'RECUSADO', variante: 'contorno' },
            recado: t(`${NS}.RECUSADO.RECADO`),
          },
          estado: estado(
            'RECUSADO',
            desde && t(`${NS}.ESTADO.RECUSOU`, { quando: desde }),
            'rubi',
            'i-lucide-key-round'
          ),
        };
      case 'senha_so_ve':
        return {
          frase: nuncaLida ? t(`${NS}.TOPO.SO_VE_PRIMEIRA`) : parou(),
          selo: SELO_PARADO,
          destaque: {
            tom: 'rubi',
            icone: 'i-lucide-key-round',
            titulo: nuncaLida
              ? t(`${NS}.SENHA_SO_VE.TITULO_PRIMEIRA`)
              : t(`${NS}.SENHA_SO_VE.TITULO`),
            texto: nuncaLida
              ? t(`${NS}.SENHA_SO_VE.TEXTO_PRIMEIRA`)
              : t(`${NS}.SENHA_SO_VE.TEXTO`),
            acao: 'recado',
            recado: nuncaLida
              ? t(`${NS}.SENHA_SO_VE.RECADO_PRIMEIRA`)
              : t(`${NS}.SENHA_SO_VE.RECADO`),
          },
          estado: {
            titulo: t('INSURANCE.CONEXAO_NOVA.CONEXAO.RECUSADA'),
            texto: desde
              ? t('INSURANCE.CONEXAO_NOVA.CONEXAO.RECUSOU_QUANDO', {
                  quando: desde,
                })
              : t('INSURANCE.CONEXAO_NOVA.CONEXAO.RECUSOU'),
            tom: 'rubi',
            icone: 'i-lucide-key-round',
          },
        };
      case 'so_ve_primeira':
        return {
          frase: t(`${NS}.TOPO.SO_VE_PRIMEIRA`),
          linha: [t(`${NS}.TOPO.SO_VE_PRIMEIRA_APOIO`)],
          selo: { texto: t(`${NS}.SELO.SEM_CONEXAO`), tom: 'neutro' },
          destaque: {
            tom: 'azul',
            icone: 'i-lucide-arrow-right',
            titulo: t(`${NS}.SO_VE_PRIMEIRA.TITULO`),
            texto: '',
            acao: 'recado',
            recado: t(`${NS}.SO_VE_PRIMEIRA.RECADO`),
          },
          estado: null,
        };
      case 'sem_cofre':
        return {
          frase: t(`${NS}.TOPO.SEM_COFRE`),
          linha: [],
          selo: SELO_SUPORTE,
          destaque: {
            tom: 'ambar',
            icone: 'i-lucide-shield-alert',
            titulo: t(`${NS}.SEM_COFRE.TITULO`),
            texto: t(`${NS}.SEM_COFRE.TEXTO`),
            acao: 'ajuda',
            ajuda: { motivo: 'SEM_COFRE', variante: 'principal' },
            rodapeDaAjuda: true,
          },
          estado: null,
        };
      case 'algo_travou': {
        const passou = passouDoPrazo(c.fora_desde, PRAZO_DO_SUPORTE_MS, agora);
        const ate = prazo(PRAZO_DO_SUPORTE_MS);
        let texto = t(`${NS}.TRAVOU.PASSOU`);
        if (!passou) {
          texto = [
            t(`${NS}.TRAVOU.TEXTO`),
            ate
              ? t(`${NS}.TRAVOU.PRAZO`, { prazo: ate })
              : t(`${NS}.TRAVOU.PRAZO_SEM_DATA`),
          ].join(' ');
        }
        return {
          frase: parou(),
          selo: passou
            ? SELO_SUPORTE
            : { texto: t(`${NS}.SELO.TENTANDO`), tom: 'esp' },
          destaque: {
            tom: 'ambar',
            icone: passou ? 'i-lucide-life-buoy' : 'i-lucide-refresh-cw',
            titulo: t(`${NS}.TRAVOU.TITULO`),
            texto,
            acao: 'ajuda',
            ajuda: {
              motivo: 'TRAVOU',
              variante: passou ? 'principal' : 'link',
            },
          },
          estado: estado(
            passou ? 'SUPORTE' : 'TENTANDO',
            tentativa && t(`${NS}.ESTADO.TENTATIVA`, { quando: tentativa })
          ),
        };
      }
      default:
        return null;
    }
  });

  // A lista do que a corretora tem fica na tela, parada, quando a conexão já leu os produtos uma vez.
  const parada = computed(
    () =>
      TELAS_PARADAS.includes(tela.value) &&
      Boolean(conexao.value.last_capability_scan_at)
  );

  return { tela, config, parada };
};
