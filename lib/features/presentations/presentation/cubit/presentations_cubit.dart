import 'dart:async';
import 'dart:convert';
import 'dart:developer';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'dart:ui' show Rect;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:moean/core/network/remote/api_service.dart';
import 'package:moean/features/exam_generation/data/models/curriculum_models.dart';
import 'package:moean/features/presentations/data/models/presentation_models.dart';
import 'package:moean/features/presentations/data/repositories/presentations_repository.dart';
import 'package:moean/features/presentations/domain/services/pptx_generator_service.dart';
import 'package:share_plus/share_plus.dart';
import 'presentations_state.dart';

class PresentationsCubit extends Cubit<PresentationsState> {
  final PresentationsRepository repository;

  PresentationsCubit(this.repository) : super(PresentationsInitial()) {
    _loadSubjects();
  }

  CurriculumStageModel? selectedStage;
  String? selectedTrack;
  CurriculumGradeModel? selectedGrade;
  CurriculumSubjectModel? selectedSubject;
  CurriculumChapterModel? selectedUnit;
  CurriculumLessonModel? selectedLesson;

  List<CurriculumStageModel> stages = [];
  SubjectDetailsModel? subjectDetails;

  List<String> get availableTracks {
    if (selectedStage == null) return [];
    return selectedStage!.grades
        .map((g) => g.track)
        .whereType<String>()
        .where((t) => t.isNotEmpty)
        .toSet()
        .toList();
  }

  List<CurriculumGradeModel> get availableGrades {
    if (selectedStage == null) return [];
    if (availableTracks.isNotEmpty) {
      if (selectedTrack == null) return [];
      return selectedStage!.grades.where((g) => g.track == selectedTrack).toList();
    }
    return selectedStage!.grades;
  }
  
  bool isDataLoading = false;
  String? dataErrorMessage;

  String selectedTemplate = 'emerald-green';
  String selectedSlidesCount = '8';

  bool get canCreate =>
      selectedStage != null &&
      selectedGrade != null &&
      selectedSubject != null &&
      selectedUnit != null &&
      selectedLesson != null;

  PresentationModel? generatedPresentation;

  Future<void> _loadSubjects() async {
    isDataLoading = true;
    dataErrorMessage = null;
    if (!isClosed) emit(PresentationsInitial());
    
    final result = await ApiService.getSubjects();
    if (isClosed) return;
    result.fold(
      (failure) => dataErrorMessage = failure.message,
      (data) => stages = data,
    );
    
    isDataLoading = false;
    if (!isClosed) emit(PresentationsInitial());
  }

  Future<void> _loadSubjectLessons(int subjectId) async {
    isDataLoading = true;
    dataErrorMessage = null;
    if (!isClosed) emit(PresentationsInitial());
    
    final result = await ApiService.getSubjectLessons(subjectId);
    if (isClosed) return;
    result.fold(
      (failure) => dataErrorMessage = failure.message,
      (data) => subjectDetails = data,
    );
    
    isDataLoading = false;
    if (!isClosed) emit(PresentationsInitial());
  }

  void updateSelection({
    CurriculumStageModel? stage,
    String? track,
    CurriculumGradeModel? grade,
    CurriculumSubjectModel? subject,
    CurriculumChapterModel? unit,
    CurriculumLessonModel? lesson,
    String? template,
    String? slidesCount,
  }) {
    if (stage != null) {
      selectedStage = stage;
      selectedTrack = null;
      selectedGrade = null;
      selectedSubject = null;
      selectedUnit = null;
      selectedLesson = null;
      subjectDetails = null;
    }
    if (track != null) {
      selectedTrack = track;
      selectedGrade = null;
      selectedSubject = null;
      selectedUnit = null;
      selectedLesson = null;
      subjectDetails = null;
    }
    if (grade != null) {
      selectedGrade = grade;
      selectedSubject = null;
      selectedUnit = null;
      selectedLesson = null;
      subjectDetails = null;
    }
    if (subject != null) {
      selectedSubject = subject;
      selectedUnit = null;
      selectedLesson = null;
      subjectDetails = null;
      _loadSubjectLessons(subject.id);
    }
    if (unit != null) {
      selectedUnit = unit;
      selectedLesson = null;
    }
    if (lesson != null) selectedLesson = lesson;
    if (template != null) selectedTemplate = template;
    if (slidesCount != null) selectedSlidesCount = slidesCount;
    
    if (!isClosed) emit(PresentationsInitial());
  }

  Future<void> createPresentation() async {
    if (!canCreate) return;

    if (!isClosed) emit(PresentationsLoading());
    
    int lessonId = selectedLesson!.id;

    final payload = {
      "lesson_id": lessonId,
      "template_id": selectedTemplate,
      "slides_count": int.tryParse(selectedSlidesCount.replaceAll(RegExp(r'[^0-9]'), '')) ?? 8,
      "slide_count": int.tryParse(selectedSlidesCount.replaceAll(RegExp(r'[^0-9]'), '')) ?? 8,
      "stage": selectedStage!.name,
      "track": selectedTrack ?? selectedGrade!.track ?? "",
      "grade": selectedGrade!.name,
      "semester": selectedLesson!.semester,
      "subject": selectedSubject!.name,
      "unit": selectedUnit!.title,
      "chapter": selectedLesson!.title,
      "lesson_title": selectedLesson!.title,
    };

    final prettyJsonPayload = const JsonEncoder.withIndent('  ').convert(payload);
    log('================ PRESENTATION PAYLOAD JSON ================');
    log(prettyJsonPayload);
    log('===========================================================');
    debugPrint('PRESENTATION PAYLOAD JSON:\n$prettyJsonPayload');

    final result = await repository.generatePresentation(
      lessonId: lessonId,
      payload: payload,
    );

    if (isClosed) return;

    result.fold(
      (error) {
        if (!isClosed) {
          if (error.startsWith('__402__:')) {
            final parts = error.split(':');
            final code = parts.length > 1 ? parts[1] : 'quota_exceeded';
            final msg = parts.length > 2 ? parts.sublist(2).join(':') : 'ترقية الحساب المطلوبة';
            emit(PresentationsPaymentRequired(msg, code));
          } else if (error.contains('Webhook returned HTTP 200') || error.contains('not valid JSON')) {
            // The n8n webhook might have started generation in the background but failed to return a JSON response.
            // Treat this as 'pending' and start polling.
            _pollPresentation(lessonId, selectedTemplate);
          } else {
            emit(PresentationsError(error));
          }
        }
      },
      (presentation) {
        if (!isClosed) {
          if (presentation.status == 'ready') {
            generatedPresentation = presentation;
            emit(PresentationsSuccess(presentation));
          } else if (presentation.status == 'failed') {
            emit(PresentationsError(presentation.generationError ?? 'فشل في إنشاء العرض'));
          } else {
            // Poll
            _pollPresentation(lessonId, selectedTemplate);
          }
        }
      },
    );
  }

  /// Builds the PPTX and returns its temp path. Throws on failure so the
  /// screen can tell the user.
  Future<String> buildPresentationFile({
    List<PresentationSlideModel>? extraSlides,
  }) async {
    if (generatedPresentation == null) {
      throw StateError('No generated presentation');
    }
    final title = selectedLesson?.title ?? 'Presentation';
    
    final presentationToDownload = extraSlides != null && extraSlides.isNotEmpty
        ? PresentationModel(
            id: generatedPresentation!.id,
            lessonId: generatedPresentation!.lessonId,
            status: generatedPresentation!.status,
            templateId: generatedPresentation!.templateId,
            filePath: generatedPresentation!.filePath,
            slideCount: generatedPresentation!.slideCount,
            generatedAt: generatedPresentation!.generatedAt,
            generationError: generatedPresentation!.generationError,
            slides: [...generatedPresentation!.slides, ...extraSlides],
          )
        : generatedPresentation!;

    return PptxGeneratorService.generatePresentation(
      presentationToDownload,
      title,
      templateId: generatedPresentation!.templateId ?? selectedTemplate,
      subjectName: selectedSubject?.name ?? '',
      gradeName: selectedGrade?.name ?? '',
      unitName: selectedUnit?.title ?? '',
    );
  }

  /// Opens the system "save as" dialog so the file lands in the device's
  /// storage (Downloads by default). Returns false if the user cancelled.
  Future<bool> savePresentationToDevice(String path) async {
    final bytes = await File(path).readAsBytes();
    final savedPath = await FilePicker.platform.saveFile(
      dialogTitle: 'حفظ العرض',
      fileName: path.split(Platform.pathSeparator).last,
      type: FileType.custom,
      allowedExtensions: ['pptx'],
      bytes: bytes,
    );
    return savedPath != null;
  }

  Future<void> sharePresentationFile(String path, {Rect? sharePositionOrigin}) async {
    final title = selectedLesson?.title ?? 'Presentation';
    // iPad needs an anchor for the share popover, or nothing appears.
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(path)],
        text: 'Presentation: $title',
        sharePositionOrigin: sharePositionOrigin,
      ),
    );
  }

  void _pollPresentation(int lessonId, String templateId) async {
    int attempts = 0;
    while (attempts < 20) {
      await Future.delayed(const Duration(seconds: 3));
      if (isClosed) return;
      attempts++;

      final result = await repository.getPresentation(
        lessonId: lessonId,
        templateId: templateId,
      );
      if (isClosed) return;

      bool stopPolling = false;
      result.fold(
        (error) {
          if (!isClosed) emit(PresentationsError(error));
          stopPolling = true;
        },
        (presentation) {
          if (presentation.status == 'ready') {
            generatedPresentation = presentation;
            if (!isClosed) emit(PresentationsSuccess(presentation));
            stopPolling = true;
          } else if (presentation.status == 'failed') {
            if (!isClosed) emit(PresentationsError(presentation.generationError ?? 'فشل في إنشاء العرض'));
            stopPolling = true;
          }
        },
      );

      if (stopPolling) return;
    }
    
    if (!isClosed) {
      emit(PresentationsError('استغرق إنشاء العرض وقتاً أطول من المعتاد. يرجى المحاولة لاحقاً.'));
    }
  }

  void reset() {
    selectedStage = null;
    selectedTrack = null;
    selectedGrade = null;
    selectedSubject = null;
    selectedUnit = null;
    selectedLesson = null;
    subjectDetails = null;
    selectedTemplate = 'emerald-green';
    selectedSlidesCount = '8';
    generatedPresentation = null;
    if (!isClosed) emit(PresentationsInitial());
  }
}
