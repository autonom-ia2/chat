<script setup>
// #3492, #4059: o topo de Cuidar dos comentários quando o Instagram não deixa ler (ou não deixou mandar no privado). Uma frase e um
// botão por estado, e o caminho até o fim em cada um (CuidarComentarios decide o estado):
// - 'desconectou': entrar de novo no Instagram, na mesma caixa; a tela volta sozinha depois do login.
// - 'nao_deu': voltou do login sem conectar (cancelou, outro @): entrar de novo. Quem entrou com o @ certo e mesmo assim
//   não deu abre, embaixo, o pedido da liberação.
// - 'em_teste': entrou, e o Instagram ainda não deixa ler: a leitura de comentários é liberada aos poucos pela Meta, e
//   quem pede somos nós (PedirLiberacaoDoInstagram). Depois de liberado, entrar de novo.
// - 'pedir': quem vê não pode entrar de novo: mandar o link desta tela a quem cuida da conta.
// Quando o link do login não veio (`falha`), a frase de apoio diz o que fazer; na recusa do servidor, com o pedido à
// equipe por e-mail.
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useMapGetter } from 'dashboard/composables/store';
import BotaoDoTopo from './BotaoDoTopo.vue';
import PedirLiberacaoDoInstagram from './PedirLiberacaoDoInstagram.vue';
import TopoDoCuidado from './TopoDoCuidado.vue';
import { useCopiarLink } from './useCopiarLink';

const props = defineProps({
  estado: { type: String, required: true },
  post: { type: Object, default: null },
  nomeDoPost: { type: String, default: '' },
  agente: { type: Object, required: true },
  perfil: { type: String, default: '' },
  caixaId: { type: Number, default: null },
  // Quantas pessoas ainda iam receber quando a conexão caiu.
  faltam: { type: Number, default: 0 },
  indo: { type: Boolean, default: false },
  falha: { type: String, default: null },
});
const emit = defineEmits(['conectar']);

const KEY = 'META_ADS_COMMENTS_AI.SCREEN.AVISO_IG';
const { t } = useI18n();
const { copiado, copiar } = useCopiarLink();

// Sem o e-mail do atendimento na instalação, o texto não promete um pedido que não existe (PedirLiberacaoDoInstagram).
const globalConfig = useMapGetter('globalConfig/get');
const comEmail = computed(() =>
  Boolean(globalConfig.value?.whatsappConnectionHelpEmail?.trim())
);
// A recusa do servidor: entrar de novo não resolve, e o pedido de ajuda vira o passo.
const soAjuda = computed(
  () => props.falha === 'suporte' && props.estado !== 'pedir'
);
const emTeste = computed(() => props.estado === 'em_teste' && !soAjuda.value);

const comPerfil = chave =>
  props.perfil
    ? t(`${KEY}.${chave}`, { perfil: props.perfil, ...props.agente })
    : t(`${KEY}.${chave}_SEM_PERFIL`, props.agente);
const titulo = computed(() => {
  if (soAjuda.value) return t(`${KEY}.SUPORTE.TITULO`);
  if (emTeste.value) return comPerfil('EM_TESTE.TITULO');
  return props.estado === 'nao_deu'
    ? t(`${KEY}.NAO_DEU.TITULO`)
    : t(`${KEY}.DESCONECTOU.TITULO`);
});
const botao = computed(() =>
  t(`${KEY}.${props.estado === 'nao_deu' ? 'DE_NOVO' : 'ENTRAR'}`)
);
const ERRO = { retry_auto: 'ERRO_RETRY_AUTO', retry: 'ERRO_RETRY' };
const texto = computed(() => {
  if (props.estado === 'pedir') return t(`${KEY}.PEDIR.TEXTO`);
  if (soAjuda.value) return t(`${KEY}.SUPORTE.TEXTO`);
  if (ERRO[props.falha])
    return t(`${KEY}.${ERRO[props.falha]}`, { botao: botao.value });
  if (emTeste.value)
    return t(`${KEY}.EM_TESTE.TEXTO${comEmail.value ? '' : '_SEM_EMAIL'}`);
  if (props.estado === 'nao_deu') return comPerfil('NAO_DEU.TEXTO');
  return props.faltam
    ? t(
        `${KEY}.DESCONECTOU.NO_MEIO`,
        { count: props.faltam, ...props.agente },
        props.faltam
      )
    : comPerfil('DESCONECTOU.TEXTO');
});

// "Entrei com o @… e mesmo assim não deu": o pedido da liberação fica recolhido, para o "Entrar de novo" ser o passo.
const abriuLiberacao = ref(false);
const raiz = ref(null);
defineExpose({
  focar: () => raiz.value?.querySelector('[data-titulo-da-tela]')?.focus(),
});
const CARTAO =
  'flex w-full flex-col items-start gap-3 rounded-2xl bg-n-solid-1 p-4 ring-1 ring-inset ring-n-weak md:p-6';
const ENTRAR =
  'inline-flex min-h-11 items-center gap-2 rounded-lg border-0 bg-transparent px-0 text-start text-base font-medium text-n-blue-11 hover:underline focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11';
</script>

<template>
  <div
    ref="raiz"
    role="alert"
    :data-ia-aviso-ig="estado"
    class="flex flex-col gap-4 md:gap-6"
  >
    <TopoDoCuidado :frase="titulo" :post="post" :nome="nomeDoPost">
      <template #apoio>
        <p data-ia-aviso-ig-texto>{{ texto }}</p>
      </template>
      <template v-if="!emTeste && !soAjuda" #default>
        <BotaoDoTopo
          v-if="estado === 'pedir'"
          data-ia-aviso-ig-copiar-link
          :texto="
            $t(`META_ADS_COMMENTS_AI.FILA.${copiado ? 'COPIADO' : 'COPIAR'}`)
          "
          :icone="copiado ? 'i-lucide-check' : 'i-lucide-link'"
          @click="copiar"
        />
        <BotaoDoTopo
          v-else
          data-ia-aviso-ig-entrar
          :texto="botao"
          icone="i-lucide-log-in"
          :indo="indo"
          @click="emit('conectar')"
        />
      </template>
    </TopoDoCuidado>

    <div v-if="soAjuda" :class="CARTAO">
      <PedirLiberacaoDoInstagram
        principal
        caso="login"
        :perfil="perfil"
        :caixa-id="caixaId"
      />
    </div>
    <div v-else-if="emTeste" :class="CARTAO">
      <PedirLiberacaoDoInstagram
        principal
        :perfil="perfil"
        :caixa-id="caixaId"
      />
      <button
        type="button"
        data-ia-aviso-ig-entrar
        :aria-busy="indo ? 'true' : undefined"
        :class="ENTRAR"
        @click="emit('conectar')"
      >
        {{ $t(`${KEY}.EM_TESTE.JA_LIBERADO`) }}
      </button>
    </div>
    <div v-else-if="estado === 'nao_deu'" :class="CARTAO">
      <button
        type="button"
        data-ia-aviso-ig-abrir-liberacao
        :aria-expanded="abriuLiberacao ? 'true' : 'false'"
        :class="ENTRAR"
        @click="abriuLiberacao = !abriuLiberacao"
      >
        {{ comPerfil('NAO_DEU.AINDA_NAO') }}
        <span
          class="size-5 shrink-0"
          :class="
            abriuLiberacao ? 'i-lucide-chevron-up' : 'i-lucide-chevron-down'
          "
          aria-hidden="true"
        />
      </button>
      <div
        v-if="abriuLiberacao"
        data-ia-aviso-ig-liberacao
        class="flex w-full flex-col items-start gap-3"
      >
        <p class="m-0 text-base leading-6 text-n-slate-11">
          {{ comPerfil('NAO_DEU.LIBERACAO') }}
        </p>
        <PedirLiberacaoDoInstagram :perfil="perfil" :caixa-id="caixaId" />
      </div>
    </div>
  </div>
</template>
