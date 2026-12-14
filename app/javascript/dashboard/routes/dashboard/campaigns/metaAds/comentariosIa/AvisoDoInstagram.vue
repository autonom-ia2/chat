<script setup>
// #3492: o aviso do alto de Cuidar dos comentários quando o Instagram não deixa ler (ou não deixou mandar o privado). Um
// título, uma frase e um botão por estado, e o caminho até o fim em cada um (CuidarComentarios decide o estado):
// - 'desconectou': entrar de novo no Instagram, na mesma caixa; a tela volta sozinha depois do login.
// - 'nao_deu': voltou do login sem conectar (cancelou, outro @): entrar de novo. Quem entrou com o @ certo e mesmo assim
//   não deu abre, embaixo, o pedido da liberação.
// - 'em_teste': entrou, e o Instagram ainda não deixa ler: a leitura de comentários é liberada aos poucos pela Meta, e
//   quem pede somos nós (PedirLiberacaoDoInstagram). Depois de liberado, entrar de novo.
// - 'pedir': quem vê não pode entrar de novo: mandar o link desta tela a quem cuida da conta.
// - 'voltou': entrou e voltou a ler.
// Quando o link do login não veio (`falha`), a linha vermelha diz o que fazer; na recusa do servidor, com o pedido à
// equipe por e-mail.
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useMapGetter } from 'dashboard/composables/store';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import Button from 'dashboard/components-next/button/Button.vue';
import PedirLiberacaoDoInstagram from './PedirLiberacaoDoInstagram.vue';

const props = defineProps({
  estado: { type: String, required: true },
  perfil: { type: String, default: '' },
  caixaId: { type: Number, default: null },
  // A lista veio, e só o privado travou: o texto fala do privado.
  soPrivado: { type: Boolean, default: false },
  indo: { type: Boolean, default: false },
  falha: { type: String, default: null },
});
const emit = defineEmits(['conectar']);

const KEY = 'META_ADS_COMMENTS_AI.SCREEN.AVISO_IG';
const { t } = useI18n();

// Sem o e-mail do atendimento na instalação, o texto não promete um pedido que não existe (PedirLiberacaoDoInstagram).
const globalConfig = useMapGetter('globalConfig/get');
const comEmail = computed(() =>
  Boolean(globalConfig.value?.whatsappConnectionHelpEmail?.trim())
);
// A recusa do servidor: entrar de novo não resolve, e o pedido de ajuda vira o passo.
const soAjuda = computed(() => props.falha === 'suporte');

const comPerfil = (chave, extra = {}) =>
  props.perfil
    ? t(`${KEY}.${chave}`, { perfil: props.perfil, ...extra })
    : t(`${KEY}.${chave}_SEM_PERFIL`, extra);

// Na recusa do servidor, o aviso inteiro fala dela: o texto do estado mandaria entrar de novo, e o botão saiu.
const titulo = computed(() =>
  soAjuda.value && props.estado !== 'pedir'
    ? t(`${KEY}.SUPORTE.TITULO`)
    : {
        desconectou: t(`${KEY}.DESCONECTOU.TITULO`),
        nao_deu: t(`${KEY}.NAO_DEU.TITULO`),
        em_teste: comPerfil('EM_TESTE.TITULO'),
        pedir: t(`${KEY}.DESCONECTOU.TITULO`),
      }[props.estado]
);
const texto = computed(() =>
  soAjuda.value && props.estado !== 'pedir'
    ? t(`${KEY}.SUPORTE.TEXTO`)
    : {
        desconectou: comPerfil(
          `DESCONECTOU.TEXTO${props.soPrivado ? '_PRIVADO' : ''}`
        ),
        nao_deu: comPerfil('NAO_DEU.TEXTO'),
        em_teste: t(
          `${KEY}.EM_TESTE.TEXTO${comEmail.value ? '' : '_SEM_EMAIL'}`
        ),
        pedir: t(`${KEY}.PEDIR.TEXTO`),
      }[props.estado]
);
const botao = computed(() =>
  props.estado === 'nao_deu' ? t(`${KEY}.DE_NOVO`) : t(`${KEY}.ENTRAR`)
);
const erro = computed(() => {
  if (!props.falha) return '';
  const chave = {
    retry_auto: 'ERRO_RETRY_AUTO',
    retry: 'ERRO_RETRY',
  }[props.falha];
  if (!chave) return '';
  return t(`${KEY}.${chave}`, { botao: botao.value });
});

// "Entrei com o @… e mesmo assim não deu": o pedido da liberação fica recolhido, para o "Entrar de novo" ser o passo.
const abriuLiberacao = ref(false);

const linkCopiado = ref(false);
const copiarLink = async () => {
  try {
    await copyTextToClipboard(window.location.href);
    linkCopiado.value = true;
  } catch {
    useAlert(t(`${KEY}.PEDIR.NAO_COPIOU`));
  }
};

// Na volta do login, o foco vem para o aviso: o leitor de tela diz o que aconteceu.
const raiz = ref(null);
defineExpose({ focar: () => raiz.value?.focus() });
</script>

<template>
  <p
    v-if="estado === 'voltou'"
    ref="raiz"
    tabindex="-1"
    role="status"
    data-ia-aviso-ig="voltou"
    class="m-0 flex items-start gap-2 rounded-2xl bg-n-teal-3 p-4 text-sm font-medium leading-6 text-n-teal-12 focus:outline-none"
  >
    <span class="i-lucide-check mt-1 size-4 shrink-0" aria-hidden="true" />
    {{ t(`${KEY}.VOLTOU`) }}
  </p>
  <section
    v-else
    ref="raiz"
    tabindex="-1"
    role="alert"
    :data-ia-aviso-ig="estado"
    class="flex flex-col items-start gap-3 rounded-2xl bg-n-amber-2 p-5 ring-1 ring-inset ring-n-amber-6 focus:outline-none"
  >
    <h2
      class="m-0 flex items-start gap-2 text-base font-semibold leading-6 text-n-amber-12"
    >
      <span
        class="i-lucide-triangle-alert mt-1 size-4 shrink-0"
        aria-hidden="true"
      />
      {{ titulo }}
    </h2>
    <p data-ia-aviso-ig-texto class="m-0 text-sm leading-6 text-n-slate-12">
      {{ texto }}
    </p>

    <template v-if="estado === 'pedir'">
      <Button
        type="button"
        data-ia-aviso-ig-copiar-link
        color="slate"
        variant="faded"
        :icon="linkCopiado ? 'i-lucide-check' : 'i-lucide-link'"
        :label="
          linkCopiado ? t(`${KEY}.PEDIR.COPIADO`) : t(`${KEY}.PEDIR.COPIAR`)
        "
        class="!min-h-11 w-full !rounded-xl sm:w-auto"
        @click="copiarLink"
      />
    </template>

    <template v-else-if="estado === 'em_teste' && !soAjuda">
      <PedirLiberacaoDoInstagram
        principal
        :perfil="perfil"
        :caixa-id="caixaId"
      />
      <div
        v-if="!soAjuda"
        class="flex w-full flex-col items-start gap-2 border-t border-n-amber-6 pt-3"
      >
        <p class="m-0 text-sm leading-6 text-n-slate-11">
          {{ t(`${KEY}.EM_TESTE.JA_LIBERADO`) }}
        </p>
        <Button
          type="button"
          data-ia-aviso-ig-entrar
          color="slate"
          variant="faded"
          icon="i-lucide-log-in"
          :label="botao"
          :is-loading="indo"
          class="!min-h-11 w-full !rounded-xl sm:w-auto"
          @click="emit('conectar')"
        />
      </div>
    </template>

    <template v-else>
      <p
        v-if="estado === 'desconectou' && !soAjuda"
        class="m-0 text-sm leading-6 text-n-slate-11"
      >
        {{ t(`${KEY}.DESCONECTOU.DICA`) }}
      </p>
      <Button
        v-if="!soAjuda"
        type="button"
        data-ia-aviso-ig-entrar
        icon="i-lucide-log-in"
        :label="botao"
        :is-loading="indo"
        class="!min-h-11 w-full !rounded-xl sm:w-auto"
        @click="emit('conectar')"
      />
    </template>

    <p
      v-if="erro && estado !== 'pedir'"
      data-ia-aviso-ig-erro
      role="status"
      class="m-0 text-sm font-medium leading-6 text-n-slate-12"
    >
      {{ erro }}
    </p>
    <PedirLiberacaoDoInstagram
      v-if="soAjuda && estado !== 'pedir'"
      principal
      caso="login"
      :perfil="perfil"
      :caixa-id="caixaId"
    />

    <template v-if="estado === 'nao_deu' && !soAjuda">
      <Button
        type="button"
        link
        color="blue"
        data-ia-aviso-ig-abrir-liberacao
        :aria-expanded="abriuLiberacao ? 'true' : 'false'"
        :icon="abriuLiberacao ? 'i-lucide-chevron-up' : 'i-lucide-chevron-down'"
        trailing-icon
        :label="comPerfil('NAO_DEU.AINDA_NAO')"
        class="min-h-11 text-left"
        @click="abriuLiberacao = !abriuLiberacao"
      />
      <div
        v-if="abriuLiberacao"
        data-ia-aviso-ig-liberacao
        class="flex w-full flex-col items-start gap-3"
      >
        <p class="m-0 text-sm leading-6 text-n-slate-11">
          {{ comPerfil('NAO_DEU.LIBERACAO') }}
        </p>
        <PedirLiberacaoDoInstagram :perfil="perfil" :caixa-id="caixaId" />
      </div>
    </template>
  </section>
</template>
