<script setup>
import { computed, useId } from 'vue';
import { useI18n } from 'vue-i18n';
import { useBranding } from 'shared/composables/useBranding';
import AgenteBotao from '../AgenteBotao.vue';
import FaltaParaAtender from './FaltaParaAtender.vue';
import PedirAjudaAEquipe from 'dashboard/routes/dashboard/settings/inbox/canais/conectar/PedirAjudaAEquipe.vue';
import { usePermissoesDaJornada } from '../../composables/usePermissoesDaJornada';
import {
  estadoDasLigacoes,
  fraseDaRegra,
  useCaminhosDasLigacoes,
} from '../../composables/useLigacoesDoAgente';

// #3530 — a linha "Ligações" no resumo da página do agente, com o mesmo desenho das outras linhas: ícone, título, a
// frase do estado real e um botão. Cada estado leva a um caminho: sem canal, escolher onde atende; canal que não é
// WhatsApp (ou, #3759, o da API oficial em coexistência), pôr o agente também num WhatsApp; WhatsApp sem ligações, abrir
// os ajustes da caixa (a aba Ligações da WAHA ou, com a porta oficial na conta, a da API oficial); sem a chave da conta,
// colocá-la (só o administrador; a equipe lê quem resolve). Sem crédito ou chave recusada pela OpenAI, a linha só diz que
// ela não atende: o caminho fica na faixa do topo da página (FaixaDaParada), que vale também para as mensagens.
// "Fazer ligações" só aparece com a etapa 5 (#3524).
// #3845: o contratado sem o nome da corretora não atende (`falta: 'corretora'`, do servidor). A linha não diz que a
// plataforma está preparando: diz que falta o nome, que até lá as ligações tocam para a equipe, e mostra o botão que
// abre o campo. Faltando também a chave, a lista "Falta para {nome} atender" (FaltaParaAtender), um item por linha, com
// quem faz cada um. Em preparo, a regra é a de quando começar.
const props = defineProps({
  ligacoes: { type: Object, required: true },
  nome: { type: String, required: true },
  podeGerenciar: { type: Boolean, default: false },
});

const emit = defineEmits(['alterar', 'abrir', 'escolherCanal', 'corretora']);

const { t } = useI18n();
const NS = 'AGENTS.JORNADA.PAGINA.LIGACOES';
const tituloId = `ligacoes-${useId()}`;
const { podeColocarChave, podeConectarCanal } = usePermissoesDaJornada();
const { colocarChave, abrirCaixa } = useCaminhosDasLigacoes();

const estado = computed(() => estadoDasLigacoes(props.ligacoes));
const canal = computed(() => props.ligacoes.canal?.nome || '');
// #3759: com a porta oficial na conta, o WhatsApp da API oficial também recebe ligações, e os textos dizem isso.
const oficial = computed(() => props.ligacoes.canal?.oficial === true);
const comPorta = computed(() => props.ligacoes.porta_oficial === true);
// Desligado (falta "Ativar as ligações pelo WhatsApp") ou pausado ("Receber ligações" desmarcado).
const oficialChave = computed(() =>
  props.ligacoes.canal?.pausado ? 'OFICIAL_PAUSADO' : 'OFICIAL_DESLIGADO'
);
// A regra já atende: a aba da caixa, ao voltar, diz que nada mais falta.
const abrirAjustes = () =>
  abrirCaixa(
    props.ligacoes.canal.id,
    props.nome,
    oficial.value ? 'calls-configuration' : 'ligacoes',
    props.ligacoes.regra?.inbound === true
  );
// O WhatsApp em que a porta não atende: quem libera é a equipe da plataforma (#3759). O pedido vai no e-mail pronto do
// Adicionar canal, com a conta e o canal já escritos.
const pedeAjuda = computed(
  () =>
    estado.value === 'canal_sem_ligacao' &&
    !!props.ligacoes.canal?.sem_porta &&
    !(props.ligacoes.canal.whatsapp && props.podeConectarCanal)
);
const comRegra = computed(() =>
  [
    'ligado',
    'sem_chave',
    'sem_credito',
    'chave_invalida',
    'agente_desligado',
    'preparando',
    'porta_fora',
  ].includes(estado.value)
);
const semCorretora = computed(() => props.ligacoes.falta === 'corretora');
const ondeFicaACorretora = computed(() =>
  t('AGENTS.JORNADA.PAGINA.BLOCO_JEITO.TITULO')
);
// Faltam o nome da corretora e a chave: a lista dos dois, com o botão de cada um dentro dela.
const faltaTudo = computed(
  () => estado.value === 'sem_chave' && semCorretora.value
);
// Falta só o nome da corretora: a linha diz isso no lugar do "preparando".
const soACorretora = computed(
  () => estado.value === 'preparando' && semCorretora.value
);
// O botão principal da linha quando falta algo que a conta resolve: colocar a chave (só o administrador) ou escrever o
// nome da corretora (abre "Nome e jeito de falar" no campo).
const acaoDoAviso = computed(() => {
  if (estado.value === 'sem_chave' && !semCorretora.value) {
    if (!podeColocarChave.value) return null;
    return {
      rotulo: `${NS}.SEM_CHAVE.COLOCAR`,
      icone: 'i-lucide-key-round',
      dado: 'colocar-chave',
      fazer: () => colocarChave(props.nome),
    };
  }
  if (!soACorretora.value) return null;
  return {
    rotulo: `${NS}.SEM_CORRETORA.ESCREVER`,
    icone: 'i-lucide-pencil',
    dado: 'escrever-corretora',
    fazer: () => emit('corretora'),
  };
});
// Por que não está atendendo, na própria linha (quem chega rolando não liga à faixa do topo).
const PARADOS = {
  agente_desligado: `${NS}.AGENTE_DESLIGADO`,
  preparando: `${NS}.PREPARANDO`,
  porta_fora: `${NS}.PORTA_FORA`,
  sem_credito: `${NS}.PARADO_SEM_CREDITO`,
  chave_invalida: `${NS}.PARADO_CHAVE_INVALIDA`,
};
const { installationName } = useBranding();
const textoParado = computed(() =>
  t(
    soACorretora.value
      ? `${NS}.SEM_CORRETORA.PARADO`
      : PARADOS[estado.value] || `${NS}.PARADO`,
    {
      nome: props.nome,
      canal: canal.value,
      ...(estado.value === 'preparando' && {
        installationName: installationName.value,
      }),
    }
  )
);
const regra = computed(() => {
  const frase = fraseDaRegra(t, NS, props.ligacoes);
  const voz = props.ligacoes.voz;
  const completa = voz
    ? `${frase} ${t(`${NS}.VOZ_${voz === 'masculina' ? 'MASCULINA' : 'FEMININA'}`)}`
    : frase;
  // #3759: com a porta fora, a regra é a de quando ela voltar; em preparo (#3845), a de quando começar.
  if (estado.value === 'porta_fora')
    return t(`${NS}.PORTA_FORA_REGRA`, { regra: completa });
  return estado.value === 'preparando' || faltaTudo.value
    ? t(`${NS}.REGRA_QUANDO_COMECAR`, { regra: completa })
    : completa;
});
// O preparo é da plataforma, não um problema da pessoa: cor neutra. O que ela resolve (ou o agente parado) é âmbar; o
// que parou de vez (crédito, chave recusada), vermelho.
const corDoParado = computed(() => {
  if (estado.value === 'preparando' && !semCorretora.value)
    return 'text-n-slate-12';
  return ['agente_desligado', 'preparando', 'porta_fora'].includes(estado.value)
    ? 'text-n-amber-11'
    : 'text-n-ruby-11';
});
const BOTAO =
  'max-sm:w-full max-sm:ring-1 max-sm:ring-inset max-sm:ring-n-blue-9 shrink-0';
</script>

<template>
  <div
    data-linha="ligacoes"
    :data-estado="estado"
    role="group"
    :aria-labelledby="tituloId"
    class="flex flex-col gap-3 p-5 sm:flex-row sm:items-start"
  >
    <div class="flex items-start flex-1 min-w-0 gap-3">
      <span
        class="grid rounded-lg place-items-center size-9 shrink-0 bg-n-alpha-2"
        aria-hidden="true"
      >
        <span class="i-lucide-phone size-5 text-n-slate-11" />
      </span>
      <div class="flex flex-col flex-1 min-w-0 gap-1">
        <h3 :id="tituloId" class="m-0 text-sm font-semibold text-n-slate-11">
          {{ t(`${NS}.TITULO`) }}
        </h3>

        <template v-if="estado === 'sem_canal'">
          <p class="m-0 text-sm text-n-slate-12">
            {{ t(`${NS}.CANAL.SEM_CANAL`, { nome }) }}
          </p>
          <p class="m-0 text-sm text-n-slate-11">
            {{
              t(
                `${NS}.CANAL.${comPorta ? 'SEM_CANAL_TEXTO_OFICIAL' : 'SEM_CANAL_TEXTO'}`,
                { nome }
              )
            }}
          </p>
        </template>

        <template v-else-if="estado === 'canal_sem_ligacao'">
          <template v-if="oficial">
            <p class="m-0 text-sm text-n-slate-12">
              {{ t(`${NS}.CANAL.${oficialChave}`, { canal }) }}
            </p>
            <p class="m-0 text-sm text-n-slate-11">
              {{
                t(
                  `${NS}.CANAL.${oficialChave}_${podeConectarCanal ? 'TEXTO' : 'EQUIPE'}`,
                  { nome }
                )
              }}
            </p>
          </template>
          <template v-else-if="ligacoes.canal.coexistencia">
            <p class="m-0 text-sm text-n-slate-12">
              {{ t(`${NS}.CANAL.COEXISTENCIA`, { canal }) }}
            </p>
            <p v-if="podeGerenciar" class="m-0 text-sm text-n-slate-11">
              {{ t(`${NS}.CANAL.COEXISTENCIA_TEXTO`, { nome }) }}
            </p>
            <p v-else class="m-0 text-sm text-n-slate-11">
              {{ t(`${NS}.CANAL.COEXISTENCIA_EQUIPE`, { nome }) }}
            </p>
          </template>
          <template v-else-if="ligacoes.canal.sem_porta">
            <p class="m-0 text-sm text-n-slate-12">
              {{ t(`${NS}.CANAL.SEM_PORTA`, { canal }) }}
            </p>
            <p class="m-0 text-sm text-n-slate-11">
              {{
                t(`${NS}.CANAL.SEM_PORTA_TEXTO`, {
                  nome,
                  installationName,
                })
              }}
            </p>
          </template>
          <template v-else-if="ligacoes.canal.whatsapp">
            <p class="m-0 text-sm text-n-slate-12">
              {{ t(`${NS}.CANAL.WHATSAPP_DESLIGADO`, { canal }) }}
            </p>
            <p class="m-0 text-sm text-n-slate-11">
              {{
                t(
                  `${NS}.CANAL.${podeConectarCanal ? 'WHATSAPP_DESLIGADO_TEXTO' : 'WHATSAPP_DESLIGADO_EQUIPE'}`,
                  { nome }
                )
              }}
            </p>
          </template>
          <template v-else>
            <p class="m-0 text-sm text-n-slate-12">
              {{ t(`${NS}.CANAL.SEM_LIGACAO`, { canal }) }}
            </p>
            <p class="m-0 text-sm text-n-slate-11">
              {{
                t(
                  `${NS}.CANAL.${comPorta ? 'SEM_LIGACAO_TEXTO_OFICIAL' : 'SEM_LIGACAO_TEXTO'}`,
                  { nome }
                )
              }}
            </p>
          </template>
        </template>

        <template v-else-if="estado === 'desligado'">
          <p class="m-0 text-sm text-n-slate-12">
            {{ t(`${NS}.DESLIGADO`, { nome }) }}
          </p>
          <p class="m-0 text-sm text-n-slate-11">
            {{ t(`${NS}.DESLIGADO_TEXTO`, { nome }) }}
          </p>
        </template>

        <p
          v-else-if="estado === 'nao_atende'"
          class="m-0 text-sm text-n-slate-12"
        >
          {{ t(`${NS}.NAO_ATENDE`, { nome }) }}
        </p>

        <template v-else-if="comRegra">
          <p v-if="estado === 'ligado'" class="m-0 text-sm text-n-slate-12">
            {{ t(`${NS}.LIGADO`, { nome, canal }) }}
          </p>
          <!-- Faltando a corretora e a chave, a lista "Falta para {nome} atender" já é o estado. -->
          <p
            v-else-if="!faltaTudo"
            class="flex items-start gap-1.5 m-0 text-sm font-medium"
            :class="corDoParado"
          >
            <span
              class="size-4 mt-0.5 shrink-0"
              :class="
                {
                  preparando: semCorretora
                    ? 'i-lucide-phone-off'
                    : 'i-lucide-clock text-n-slate-11',
                  porta_fora: 'i-lucide-phone-forwarded',
                }[estado] || 'i-lucide-phone-off'
              "
              aria-hidden="true"
            />
            {{ textoParado }}
          </p>
          <p
            v-if="estado === 'preparando' && !semCorretora"
            data-preparando-texto
            class="m-0 text-sm text-n-slate-11"
          >
            {{ t(`${NS}.PREPARANDO_TEXTO`, { installationName }) }}
          </p>
          <p
            v-if="estado === 'porta_fora'"
            data-porta-fora-texto
            class="m-0 text-sm text-n-slate-11"
          >
            {{ t(`${NS}.PORTA_FORA_TEXTO`, { nome }) }}
          </p>
          <template v-if="soACorretora">
            <p data-ate-la class="m-0 text-sm text-n-slate-11">
              {{ t(`${NS}.ATE_LA`) }}
            </p>
            <p
              v-if="!podeGerenciar"
              data-corretora-equipe
              class="m-0 text-sm text-n-slate-11"
            >
              {{
                t(`${NS}.SEM_CORRETORA.EQUIPE`, { onde: ondeFicaACorretora })
              }}
            </p>
          </template>
          <!-- Faltando os dois, primeiro o que falta; a regra ("Quando começar: …") vem depois. -->
          <FaltaParaAtender
            v-if="faltaTudo"
            class="mt-1 mb-1 max-sm:mt-4 max-sm:-ms-12"
            :nome="nome"
            :corretora="podeGerenciar ? 'escrever' : 'equipe'"
            :chave="podeColocarChave ? 'colocar' : 'equipe'"
            destaque
            @escrever="emit('corretora')"
            @colocar="colocarChave(nome)"
          />
          <p
            data-regra
            class="m-0 text-sm text-n-slate-11"
            :class="{ 'max-sm:-ms-12': faltaTudo }"
          >
            {{ regra }}
          </p>

          <div
            v-if="!faltaTudo && estado === 'sem_chave'"
            data-aviso-chave
            class="flex flex-col gap-1 p-3 mt-2 max-sm:-ms-12 text-sm rounded-xl bg-n-amber-2 ring-1 ring-inset ring-n-amber-6 text-n-slate-12"
          >
            <p class="flex items-start gap-1.5 m-0 font-medium">
              <span
                class="i-lucide-key-round size-4 mt-0.5 shrink-0 text-n-amber-11"
                aria-hidden="true"
              />
              {{
                t(
                  `${NS}.SEM_CHAVE.${podeColocarChave ? 'TITULO_ADMIN' : 'TITULO_EQUIPE'}`
                )
              }}
            </p>
            <p class="m-0 text-n-slate-11 ps-[22px]">
              {{
                t(
                  `${NS}.SEM_CHAVE.${podeColocarChave ? 'TEXTO_ADMIN' : 'TEXTO_EQUIPE'}`,
                  { nome }
                )
              }}
            </p>
          </div>
        </template>
      </div>
    </div>

    <!-- Quem libera esse WhatsApp é a equipe da plataforma: qualquer pessoa da conta pode pedir ajuda. -->
    <PedirAjudaAEquipe
      v-if="pedeAjuda"
      data-pedir-ajuda
      motivo="SEM_PORTA"
      prefixo="CANAL_LIGACOES.AJUDA"
      :caixa="{ id: ligacoes.canal.id, name: ligacoes.canal.nome }"
      oficial
      class="shrink-0 sm:max-w-xs"
      :rotulo="t(`${NS}.CANAL.PEDIR_AJUDA`)"
    >
      <template #botao="{ pedir, texto }">
        <AgenteBotao
          :class="BOTAO"
          variante="contorno"
          icone="i-lucide-life-buoy"
          @click="pedir"
        >
          {{ texto }}
        </AgenteBotao>
      </template>
    </PedirAjudaAEquipe>
    <template v-else-if="podeGerenciar">
      <AgenteBotao
        v-if="estado === 'sem_canal'"
        data-escolher-canal
        :class="BOTAO"
        variante="contorno"
        @click="emit('escolherCanal')"
      >
        {{ t(`${NS}.CANAL.POR_NUM_WHATSAPP`, { nome }) }}
      </AgenteBotao>
      <template v-else-if="estado === 'canal_sem_ligacao'">
        <AgenteBotao
          v-if="ligacoes.canal.whatsapp && podeConectarCanal"
          data-abrir-caixa
          :class="BOTAO"
          variante="contorno"
          @click="abrirAjustes"
        >
          {{ t(`${NS}.CANAL.ABRIR_CAIXA`) }}
        </AgenteBotao>
        <AgenteBotao
          v-else-if="!ligacoes.canal.whatsapp"
          data-por-no-whatsapp
          :class="BOTAO"
          variante="contorno"
          @click="emit('abrir', 'onde')"
        >
          {{ t(`${NS}.CANAL.POR_NUM_WHATSAPP`, { nome }) }}
        </AgenteBotao>
      </template>
      <AgenteBotao
        v-else-if="estado === 'desligado'"
        data-ativar
        :class="BOTAO"
        variante="contorno"
        @click="emit('alterar')"
      >
        {{ t(`${NS}.ATIVAR`) }}
      </AgenteBotao>
      <div
        v-else-if="acaoDoAviso"
        class="flex flex-col items-end gap-2 shrink-0 max-sm:w-full max-sm:items-stretch"
      >
        <AgenteBotao
          :data-acao-do-aviso="acaoDoAviso.dado"
          class="max-sm:w-full"
          :icone="acaoDoAviso.icone"
          @click="acaoDoAviso.fazer"
        >
          {{ t(acaoDoAviso.rotulo) }}
        </AgenteBotao>
        <AgenteBotao
          data-alterar="ligacoes"
          :class="BOTAO"
          variante="fantasma"
          :aria-label="t(`${NS}.ALTERAR_ARIA`)"
          @click="emit('alterar')"
        >
          {{ t('AGENTS.JORNADA.PAGINA.ALTERAR') }}
        </AgenteBotao>
      </div>
      <AgenteBotao
        v-else
        data-alterar="ligacoes"
        :class="BOTAO"
        variante="fantasma"
        :aria-label="t(`${NS}.ALTERAR_ARIA`)"
        @click="emit('alterar')"
      >
        {{ t('AGENTS.JORNADA.PAGINA.ALTERAR') }}
      </AgenteBotao>
    </template>
  </div>
</template>
